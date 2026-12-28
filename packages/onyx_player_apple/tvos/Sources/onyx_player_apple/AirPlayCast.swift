import AVFoundation
import AVKit
import Foundation

#if os(macOS)
  import FlutterMacOS
#else
  import Flutter
#endif

// La diffusion AirPlay depuis l'iPhone (ADR 2026-12-08-fytroz-diffusion-cast-
// et-airplay). Hors de Pigeon, par un canal de méthodes et un canal
// d'événements : le contrat est petit, et il se régénère sans outil.
//
// AetherEngine lit un flux qu'il sert lui-même, sur le téléphone : une Apple TV
// ne peut pas aller le chercher. La diffusion a donc son propre AVPlayer, qui
// ne dessine nulle part sur l'iPhone et lit la session HLS du serveur, ticket
// dans l'URL. Une fois la sortie AirPlay choisie (le bouton du système,
// `AVRoutePickerView`), c'est l'Apple TV qui va chercher le flux, et l'iPhone
// ne fait plus que la télécommande.
//
// Seulement sur iPhone : sur Mac et Apple TV, ce fichier ne compile rien.
#if os(iOS)

  final class AirPlayCast: NSObject, FlutterStreamHandler {
    static let methodChannel = "onyx_player_apple/airplay"
    static let eventChannel = "onyx_player_apple/airplay/events"

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var observations: [NSKeyValueObservation] = []
    private var sink: FlutterEventSink?
    private var audioOptions: [AVMediaSelectionOption] = []
    private var legibleOptions: [AVMediaSelectionOption] = []
    private var ended = false
    private let detector = AVRouteDetector()
    private var startWatch: Task<Void, Never>?
    /// L'URL chargée d'avance par `prepare`, en pause, pas encore lue.
    private var preparedURL: URL?
    /// La liste des écrans AirPlay du système est ouverte.
    private var picking = false
    /// Le dernier bouton AirPlay posé dans l'interface : `showPicker` ouvre sa
    /// liste.
    fileprivate static weak var picker: AVRoutePickerView?
    fileprivate static weak var shared: AirPlayCast?

    /// Tant qu'une diffusion se choisit ou tourne, le lecteur du téléphone n'a
    /// pas droit à la sortie AirPlay. AetherEngine la prend sinon aussi : il
    /// reconstruit sa session vers le téléviseur (`handleExternalPlaybackChange`)
    /// pendant que celle-ci s'y ouvre, et les deux se la disputent.
    static let claimChanged = Notification.Name("onyx.airplay.claimChanged")
    private(set) static var claimsRoute = false {
      didSet {
        guard claimsRoute != oldValue else { return }
        NotificationCenter.default.post(name: claimChanged, object: nil)
      }
    }

    static func register(with messenger: FlutterBinaryMessenger) -> AirPlayCast {
      let cast = AirPlayCast()
      shared = cast
      let methods = FlutterMethodChannel(name: methodChannel, binaryMessenger: messenger)
      methods.setMethodCallHandler { call, result in cast.handle(call, result: result) }
      FlutterEventChannel(name: eventChannel, binaryMessenger: messenger)
        .setStreamHandler(cast)
      NotificationCenter.default.addObserver(
        cast, selector: #selector(AirPlayCast.routeChanged),
        name: AVAudioSession.routeChangeNotification, object: nil)
      return cast
    }

    // MARK: - Canal de méthodes

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "routeName":
        result(Self.airPlayRouteName())
      case "showPicker":
        // Un canal de méthodes appelle toujours sur le fil principal.
        result(MainActor.assumeIsolated { Self.showPicker() })
      case "prepare", "load":
        guard let raw = args["url"] as? String, let url = URL(string: raw) else {
          result(FlutterError(code: "bad_url", message: "URL de flux invalide", details: nil))
          return
        }
        if call.method == "prepare" {
          prepare(url)
        } else {
          load(url, start: (args["start"] as? NSNumber)?.doubleValue ?? 0)
        }
        result(nil)
      case "play":
        player?.play()
        result(nil)
      case "pause":
        player?.pause()
        result(nil)
      case "seek":
        let seconds = (args["seconds"] as? NSNumber)?.doubleValue ?? 0
        player?.seek(
          to: CMTime(seconds: seconds, preferredTimescale: 600),
          toleranceBefore: .zero, toleranceAfter: .zero)
        result(nil)
      case "selectAudio":
        select(index: (args["index"] as? NSNumber)?.intValue, in: .audible, options: audioOptions)
        result(nil)
      case "selectSubtitle":
        select(
          index: (args["index"] as? NSNumber)?.intValue, in: .legible, options: legibleOptions)
        result(nil)
      case "stop":
        stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // MARK: - Lecture

    /// Charge [url] en pause pendant que la liste AirPlay est ouverte : les
    /// playlists et le premier segment sont là quand l'écran est choisi, et
    /// `load` n'a plus qu'à lancer la lecture.
    private func prepare(_ url: URL) {
      // Déjà en lecture : l'écran a été choisi avant la fin de la préparation.
      if (player?.currentItem?.asset as? AVURLAsset)?.url == url { return }
      mount(url)
      preparedURL = url
      // De quoi partir, pas plus : une fois l'écran choisi, c'est le
      // téléviseur qui télécharge.
      player?.currentItem?.preferredForwardBufferDuration = 4
    }

    private func load(_ url: URL, start: Double) {
      Self.claimsRoute = true
      try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
      try? AVAudioSession.sharedInstance().setActive(true)
      let ready = preparedURL == url && player?.currentItem != nil
        && player?.currentItem?.status != .failed
      preparedURL = nil
      if ready {
        player?.currentItem?.preferredForwardBufferDuration = 0
      } else {
        mount(url)
      }
      if start > 0 {
        player?.seek(to: CMTime(seconds: start, preferredTimescale: 600))
      }
      player?.play()
      startPromptly()
    }

    /// Pose [url] dans le lecteur. Le même AVPlayer sert toute la diffusion :
    /// la sortie AirPlay lui appartient, et en créer un autre à chaque saut
    /// renvoyait le téléviseur à son accueil avant de le reprendre.
    private func mount(_ url: URL) {
      forgetItem()
      let item = AVPlayerItem(url: url)
      let player: AVPlayer
      if let current = self.player {
        player = current
        player.pause()
        player.replaceCurrentItem(with: item)
      } else {
        player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        self.player = player
        timeObserver = player.addPeriodicTimeObserver(
          forInterval: CMTime(seconds: 1, preferredTimescale: 1), queue: .main
        ) { [weak self] _ in self?.emit() }
      }
      ended = false

      observations = [
        player.observe(\.timeControlStatus) { [weak self] _, _ in self?.emit() },
        player.observe(\.isExternalPlaybackActive) { [weak self] _, _ in self?.emit() },
        item.observe(\.status) { [weak self] item, _ in
          guard let self else { return }
          if item.status == .readyToPlay { self.loadSelectionGroups(item) }
          self.emit()
        },
      ]
      NotificationCenter.default.addObserver(
        self, selector: #selector(itemEnded),
        name: .AVPlayerItemDidPlayToEndTime, object: item)
    }

    /// Part dès que la réserve suffit, avec la règle de `FastStart` : AVPlayer
    /// attend sinon plusieurs segments avant la première image. Jamais sur un
    /// tampon vide, qu'il prendrait pour une panne.
    private func startPromptly() {
      startWatch?.cancel()
      let item = player?.currentItem
      startWatch = Task { @MainActor [weak self] in
        let deadline = ContinuousClock.now + .seconds(20)
        while !Task.isCancelled, ContinuousClock.now < deadline {
          try? await Task.sleep(for: .milliseconds(50))
          guard !Task.isCancelled, let player = self?.player, let item,
                player.currentItem === item
          else { return }
          switch player.timeControlStatus {
          case .waitingToPlayAtSpecifiedRate:
            guard player.reasonForWaitingToPlay == .toMinimizeStalls,
                  !item.isPlaybackBufferEmpty,
                  FastStart.isEnough(ahead: FastStart.bufferedAhead(of: item), fillRate: nil)
            else { continue }
            player.playImmediately(atRate: 1)
            return
          default:
            // En lecture : c'est parti. En pause : on l'a demandée.
            return
          }
        }
      }
    }

    /// Cesse d'écouter l'élément en cours, sans toucher au lecteur.
    private func forgetItem() {
      startWatch?.cancel()
      startWatch = nil
      preparedURL = nil
      observations.forEach { $0.invalidate() }
      observations = []
      NotificationCenter.default.removeObserver(
        self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
      audioOptions = []
      legibleOptions = []
    }

    private func loadSelectionGroups(_ item: AVPlayerItem) {
      Task { @MainActor [weak self] in
        let audible = try? await item.asset.loadMediaSelectionGroup(for: .audible)
        let legible = try? await item.asset.loadMediaSelectionGroup(for: .legible)
        guard let self, self.player?.currentItem === item else { return }
        self.audioOptions = audible?.options ?? []
        self.legibleOptions = legible?.options ?? []
        self.emit()
      }
    }

    private func select(
      index: Int?, in characteristic: AVMediaCharacteristic, options: [AVMediaSelectionOption]
    ) {
      guard let item = player?.currentItem else { return }
      Task { @MainActor in
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: characteristic)
        else { return }
        if let index, index >= 0, index < options.count {
          item.select(options[index], in: group)
        } else {
          // Aucune : seuls les sous-titres se retirent, l'audio garde le sien.
          if characteristic == .legible { item.select(nil, in: group) }
        }
      }
    }

    private func stop() {
      forgetItem()
      if let observer = timeObserver { player?.removeTimeObserver(observer) }
      timeObserver = nil
      player?.pause()
      player?.replaceCurrentItem(with: nil)
      player = nil
      Self.claimsRoute = false
    }

    // MARK: - Choix de l'écran

    /// Ouvre la liste des écrans AirPlay. iOS ne la donne à aucune app et n'a
    /// pas d'appel public pour l'ouvrir : on touche à sa place le bouton que
    /// contient `AVRoutePickerView`. Rend faux s'il n'y est plus ; le bouton
    /// visible reste alors à toucher.
    @MainActor private static func showPicker() -> Bool {
      guard let picker, picker.window != nil, let target = button(in: picker) else {
        return false
      }
      target.sendActions(for: .touchUpInside)
      return true
    }

    @MainActor private static func button(in view: UIView) -> UIButton? {
      for child in view.subviews {
        if let found = child as? UIButton ?? button(in: child) { return found }
      }
      return nil
    }

    fileprivate func pickerChanged(open: Bool) {
      picking = open
      // Avant que l'écran ne soit choisi : après, le lecteur du téléphone
      // l'aurait déjà pris.
      if open { Self.claimsRoute = true }
      emit()
    }

    @objc private func itemEnded() {
      ended = true
      emit()
    }

    @objc private func routeChanged() {
      emit()
    }

    // MARK: - Événements

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
      -> FlutterError?
    {
      sink = events
      // La catégorie d'un lecteur de films, sans prendre le son aux autres
      // apps : c'est elle qui fait proposer les Apple TV au sélecteur, et
      // dire à `currentRoute` celle qu'on y choisit.
      try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
      detector.isRouteDetectionEnabled = true
      emit()
      return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
      sink = nil
      detector.isRouteDetectionEnabled = false
      return nil
    }

    private func emit() {
      // Les observations KVO d'AVPlayerItem peuvent arriver hors du fil
      // principal ; le canal d'événements ne s'appelle que depuis lui.
      guard Thread.isMainThread else {
        DispatchQueue.main.async { [weak self] in self?.emit() }
        return
      }
      guard let sink else { return }
      var event: [String: Any] = [
        "routesAvailable": detector.multipleRoutesDetected,
        "picking": picking,
      ]
      if let route = Self.airPlayRouteName() { event["route"] = route }
      if let player, let item = player.currentItem {
        let duration = item.duration.seconds
        event["external"] = player.isExternalPlaybackActive
        event["position"] = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0
        event["duration"] = duration.isFinite ? duration : 0
        event["state"] = Self.state(of: player, item: item, ended: ended)
        event["audio"] = audioOptions.map { $0.displayName }
        event["subtitles"] = legibleOptions.map { $0.displayName }
        if let error = item.error { event["error"] = error.localizedDescription }
      }
      sink(event)
    }

    private static func state(of player: AVPlayer, item: AVPlayerItem, ended: Bool) -> String {
      if item.status == .failed { return "failed" }
      if ended { return "ended" }
      if item.status != .readyToPlay { return "loading" }
      switch player.timeControlStatus {
      case .playing: return "playing"
      case .waitingToPlayAtSpecifiedRate: return "buffering"
      default: return "paused"
      }
    }

    /// Le nom de l'Apple TV (ou de l'écran AirPlay) où part le son, ou nil.
    private static func airPlayRouteName() -> String? {
      AVAudioSession.sharedInstance().currentRoute.outputs
        .first { $0.portType == .airPlay }?.portName
    }
  }

  /// Le bouton AirPlay du système, posé dans l'interface Flutter.
  final class AirPlayPickerFactory: NSObject, FlutterPlatformViewFactory {
    /// Doit correspondre au `viewType` de `AirPlayRouteButton`, côté Dart.
    static let viewType = "onyx_player_apple/airplay_picker"

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
      -> FlutterPlatformView
    {
      AirPlayPicker(frame: frame)
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
      FlutterStandardMessageCodec.sharedInstance()
    }
  }

  final class AirPlayPicker: NSObject, FlutterPlatformView {
    private let picker: AVRoutePickerView

    init(frame: CGRect) {
      picker = AVRoutePickerView(frame: frame)
      // Les Apple TV d'abord : c'est un écran qu'on cherche, pas une enceinte.
      picker.prioritizesVideoDevices = true
      picker.tintColor = .white
      picker.activeTintColor = .systemBlue
      picker.backgroundColor = .clear
      super.init()
      picker.delegate = self
      AirPlayCast.picker = picker
    }

    func view() -> UIView {
      picker
    }
  }

  extension AirPlayPicker: AVRoutePickerViewDelegate {
    func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
      AirPlayCast.shared?.pickerChanged(open: true)
    }

    func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
      AirPlayCast.shared?.pickerChanged(open: false)
    }
  }

#endif
