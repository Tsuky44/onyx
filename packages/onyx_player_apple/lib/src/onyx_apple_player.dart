import 'messages.g.dart';
import 'messages.g.dart' as pigeon show engineLog;

export 'messages.g.dart'
    show
        OnyxAppleDeviceCapabilities,
        OnyxAppleNowPlayingInfo,
        OnyxAppleRemoteCommand,
        OnyxAppleRemoteCommandKind,
        OnyxApplePlaybackState,
        OnyxApplePictureInPicture,
        OnyxApplePlaybackStats,
        OnyxApplePlayerErrorKind,
        OnyxApplePlayerStatus,
        OnyxAppleSubtitleBitmap,
        OnyxAppleSubtitleFrame,
        OnyxAppleTrack,
        OnyxAppleVideoFit,
        OnyxAppleVideoSize;

/// Les flux natifs, ouverts une seule fois pour tout le processus.
///
/// Pigeon crée un `EventChannel` neuf à chaque appel, et deux canaux du même
/// nom se disputent un seul émetteur côté natif : le second écouteur remplace
/// le premier, et l'annulation de l'un coupe l'autre. Le passage à l'épisode
/// suivant construit le lecteur suivant avant de détruire le précédent, donc
/// deux lecteurs vivants au même instant arrivent vraiment. Même raison que
/// sur Android.
Stream<OnyxApplePlayerStatus>? _sharedStatuses;
Stream<OnyxAppleSubtitleFrame>? _sharedSubtitles;
Stream<OnyxApplePictureInPicture>? _sharedPictureInPicture;
Stream<List<String>>? _sharedEngineLog;
Stream<OnyxAppleRemoteCommand>? _sharedRemoteCommands;

Stream<OnyxApplePlayerStatus> _nativeStatuses() =>
    _sharedStatuses ??= statusChanged().asBroadcastStream();

Stream<OnyxApplePictureInPicture> _nativePictureInPicture() =>
    _sharedPictureInPicture ??= pictureInPictureChanged().asBroadcastStream();

Stream<OnyxAppleSubtitleFrame> _nativeSubtitles() =>
    _sharedSubtitles ??= subtitlesChanged().asBroadcastStream();

Stream<OnyxAppleRemoteCommand> _nativeRemoteCommands() =>
    _sharedRemoteCommands ??= remoteCommandReceived().asBroadcastStream();

/// Un lecteur AetherEngine, vu de Dart.
///
/// La classe ne fait presque rien : elle possède un identifiant, relaie les
/// commandes au contrat généré et filtre les flux globaux sur ce qui la
/// concerne. Toute la logique de lecture appartient au contrôleur de l'app.
class OnyxApplePlayer {
  OnyxApplePlayer._(this._id, this._api);

  final int _id;
  final OnyxApplePlayerApi _api;

  bool _released = false;

  /// Le journal d'AetherEngine, tous lecteurs confondus, par paquets de
  /// lignes. Le ticket de lecture y est déjà masqué.
  static Stream<List<String>> get engineLog => _sharedEngineLog ??= pigeon
      .engineLog()
      .map((lines) => lines.cast<String>())
      .asBroadcastStream();

  /// L'ouverture et la fermeture de la fenêtre d'image dans l'image, tous
  /// lecteurs confondus ; [OnyxApplePictureInPicture.playerId] dit lequel.
  static Stream<OnyxApplePictureInPicture> get pictureInPictureChanges =>
      _nativePictureInPicture();

  /// Si l'appareil sait faire l'image dans l'image : iPhone et iPad.
  static Future<bool> supportsPictureInPicture() =>
      OnyxApplePlayerApi().supportsPictureInPicture();

  /// Ce que la puce décode en matériel. Une Apple TV HD n'a pas de décodeur
  /// HEVC : l'app demande alors ces fichiers transcodés au serveur.
  static Future<OnyxAppleDeviceCapabilities> deviceCapabilities() =>
      OnyxApplePlayerApi().deviceCapabilities();

  /// Paie d'avance ce que le premier lecteur du processus paie une seule
  /// fois : le chargement des bibliothèques FFmpeg d'AetherEngine, son pont
  /// de journal, la catégorie de la session audio. Un lecteur créé puis
  /// détruit, sans rien ouvrir ; c'est le chemin d'un écran de lecture
  /// refermé avant son ouverture.
  static Future<void> prewarm() async {
    final player = await create();
    await player.release();
  }

  /// Avance le début et l'index de [url] pour sa prochaine ouverture, sans
  /// lecteur ni décodeur. Une seule URL à la fois.
  static Future<void> preload(String url, {required int headBytes}) =>
      OnyxApplePlayerApi().preload(url, headBytes);

  /// Rend ce que [preload] a gardé pour [url], et elle seule.
  static Future<void> cancelPreload(String url) =>
      OnyxApplePlayerApi().cancelPreload(url);

  /// Crée le lecteur natif. Rien n'est chargé tant qu'[open] n'est pas appelé.
  static Future<OnyxApplePlayer> create() async {
    final api = OnyxApplePlayerApi();
    final id = await api.create();
    return OnyxApplePlayer._(id, api);
  }

  /// L'identifiant à passer à la vue. La vue se rattache au lecteur plutôt
  /// que de le créer, pour que Flutter puisse la reconstruire sans
  /// interrompre la lecture.
  int get id => _id;

  /// Chaque changement d'état de *ce* lecteur.
  Stream<OnyxApplePlayerStatus> get statuses =>
      _nativeStatuses().where((status) => status.playerId == _id);

  /// Les sous-titres de *ce* lecteur, à chaque changement de réplique.
  Stream<OnyxAppleSubtitleFrame> get subtitles =>
      _nativeSubtitles().where((frame) => frame.playerId == _id);

  /// Les commandes de la carte « À l'écoute » de *ce* lecteur (écran
  /// verrouillé, centre de contrôle, écouteurs), une fois [setNowPlaying]
  /// posé. iPhone et iPad seulement.
  Stream<OnyxAppleRemoteCommand> get remoteCommands =>
      _nativeRemoteCommands().where((command) => command.playerId == _id);

  /// Ce que la carte « À l'écoute » montre de ce lecteur, ou null pour la
  /// rendre au moteur. Tient d'une ouverture à l'autre. Sans effet sur Mac et
  /// Apple TV.
  Future<void> setNowPlaying(OnyxAppleNowPlayingInfo? info) =>
      _api.setNowPlaying(_id, info);

  /// Charge [url] (fichier du serveur, chemin d'un téléchargement ou session
  /// HLS) en se plaçant à [startPosition] dans le même geste.
  /// [audioStreamIndex] : la piste audio à charger d'emblée, par son index de
  /// flux dans le conteneur.
  Future<void> open(
    String url, {
    Duration startPosition = Duration.zero,
    bool play = false,
    int? audioStreamIndex,
  }) => _api.open(
    _id,
    url,
    startPosition.inMilliseconds,
    play,
    audioStreamIndex,
  );

  Future<void> play() => _api.play(_id);

  Future<void> pause() => _api.pause(_id);

  Future<void> seekTo(Duration position) =>
      _api.seekTo(_id, position.inMilliseconds);

  /// Décharge le média sans détruire le lecteur, ni rendre le mode de
  /// l'écran : l'épisode suivant arrive souvent juste derrière.
  Future<void> stop() => _api.stop(_id);

  Future<void> setVolume(double volume) => _api.setVolume(_id, volume);

  Future<void> setRate(double rate) => _api.setRate(_id, rate);

  /// Le cadrage de l'image dans la vue, appliqué par la couche vidéo.
  Future<void> setVideoFit(OnyxAppleVideoFit fit) => _api.setVideoFit(_id, fit);

  /// Posé avant l'ouverture : changer d'audio après coup reconstruit la
  /// session.
  Future<void> setPreferredAudioLanguages(List<String> priorities) =>
      _api.setPreferredAudioLanguages(_id, priorities);

  Future<void> selectAudioTrack(String trackId) =>
      _api.selectAudioTrack(_id, trackId);

  /// [trackId] nul coupe les sous-titres.
  Future<void> selectSubtitleTrack(String? trackId) =>
      _api.selectSubtitleTrack(_id, trackId);

  /// Pose (ou retire, avec null) le WebVTT que le serveur a produit.
  Future<void> setExternalSubtitle(
    String? vtt, {
    String? language,
    String? title,
  }) => _api.setExternalSubtitle(_id, vtt, language, title);

  /// L'état à cet instant, pour s'amorcer sans attendre le premier événement.
  Future<OnyxApplePlayerStatus> status() => _api.status(_id);

  Future<OnyxApplePlaybackStats> stats() => _api.stats(_id);

  /// Arme la fenêtre pour ce lecteur : le système l'ouvre alors de lui-même
  /// quand l'utilisateur quitte l'app en plein film.
  Future<void> setPictureInPictureArmed(bool armed) =>
      _api.setPictureInPictureArmed(_id, armed);

  /// Détruit le lecteur natif et rend le mode de l'écran. Sans appel,
  /// AetherEngine garde sa connexion et son serveur local ouverts.
  Future<void> release() async {
    if (_released) return;
    _released = true;
    await _api.release(_id);
  }
}
