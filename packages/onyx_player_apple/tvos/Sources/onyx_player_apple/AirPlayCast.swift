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

    static func register(with messenger: FlutterBinaryMessenger) -> AirPlayCast {
      let cast = AirPlayCast()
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
      case "load":
        guard let raw = args["url"] as? String, let url = URL(string: raw) else {
          result(FlutterError(code: "bad_url", message: "URL de flux invalide", details: nil))
          return
        }
        load(url, start: (args["start"] as? NSNumber)?.doubleValue ?? 0)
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

    private func load(_ url: URL, start: Double) {
      stop()
      try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
      try? AVAudioSession.sharedInstance().setActive(true)
      let item = AVPlayerItem(url: url)
      let player = AVPlayer(playerItem: item)
      player.allowsExternalPlayback = true
      player.usesExternalPlaybackWhileExternalScreenIsActive = true
      self.player = player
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
      timeObserver = player.addPeriodicTimeObserver(
        forInterval: CMTime(seconds: 1, preferredTimescale: 1), queue: .main
      ) { [weak self] _ in self?.emit() }

      if start > 0 {
        player.seek(to: CMTime(seconds: start, preferredTimescale: 600))
      }
      player.play()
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
      if let observer = timeObserver { player?.removeTimeObserver(observer) }
      timeObserver = nil
      observations.forEach { $0.invalidate() }
      observations = []
      NotificationCenter.default.removeObserver(
        self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
      player?.pause()
      player?.replaceCurrentItem(with: nil)
      player = nil
      audioOptions = []
      legibleOptions = []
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
        "routesAvailable": detector.multipleRoutesDetected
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
    }

    func view() -> UIView {
      picker
    }
  }

#endif
