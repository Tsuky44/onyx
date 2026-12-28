import 'package:pigeon/pigeon.dart';

/// Le contrat entre le lecteur Dart et AetherEngine.
///
/// C'est la seule source de vérité : les deux côtés sont générés à partir
/// d'ici. Après toute modification :
///
/// ```
/// dart run pigeon --input pigeons/messages.dart
/// dart run tool/sync_tvos.dart
/// ```
///
/// Le second pas n'est pas facultatif. Pigeon n'importe `Flutter` que sous
/// `os(iOS)`, ce qui laisse l'Apple TV sans le module ; le script corrige la
/// garde puis recopie les sources vers `tvos/`.
///
/// Ne rien écrire à la main dans `messages.g.dart` / `Messages.g.swift`.
@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/messages.g.dart',
    dartOptions: DartOptions(),
    swiftOut:
        'darwin/onyx_player_apple/Sources/onyx_player_apple/Messages.g.swift',
    swiftOptions: SwiftOptions(),
    dartPackageName: 'onyx_player_apple',
  ),
)
/// Où en est le lecteur. Le même vocabulaire que sur Android, pour que les
/// deux sessions de l'app se lisent de la même façon.
enum OnyxApplePlaybackState {
  /// Rien de chargé, ou lecture arrêtée.
  idle,

  /// Ouverture, saut ou réserve vide : l'image n'avance pas en attendant des
  /// données.
  buffering,

  /// Prêt à jouer, ou en train de jouer.
  ready,

  /// Arrivé au bout. Terminal : il faut rouvrir pour relire.
  ended,
}

/// Pourquoi une ouverture a échoué.
///
/// Le détail porte une décision : un fichier que l'appareil ne sait pas lire
/// se rattrape par le transcodage du serveur, une source injoignable non.
enum OnyxApplePlayerErrorKind {
  unsupported,
  source,
  unknown,
}

/// Comment l'image occupe la vue.
///
/// C'est la couche vidéo qui cadre (`videoGravity`), pas la taille de la vue :
/// la vue garde celle de l'écran.
enum OnyxAppleVideoFit {
  /// L'image entière, avec des bandes s'il le faut.
  contain,

  /// La vue remplie, l'image rognée sur ce qui dépasse.
  cover,
}

/// Une piste qu'AetherEngine a énumérée.
class OnyxAppleTrack {
  OnyxAppleTrack({
    required this.id,
    required this.codec,
    required this.channels,
    required this.isDefault,
    required this.isForced,
    required this.isAtmos,
    required this.isBitmap,
    required this.isContainerStream,
    this.title,
    this.language,
  });

  /// L'index du flux dans le conteneur (`TrackInfo.id`), en texte : c'est ce
  /// que `PlaybackTrack.id` attend.
  final String id;
  final String? title;
  final String? language;

  /// Le nom libavcodec : `truehd`, `hdmv_pgs_subtitle`…
  final String codec;

  /// 0 pour une piste de sous-titres.
  final int channels;
  final bool isDefault;
  final bool isForced;

  /// E-AC-3 JOC : le lit d'objets passe tel quel jusqu'à la sortie.
  final bool isAtmos;

  /// Sous-titres image (PGS, VobSub, DVB), dessinés en bitmap.
  final bool isBitmap;

  /// Un vrai flux du conteneur. Faux pour un sous-titre externe posé par
  /// l'app, et pour les sous-titres CEA-608 que le moteur extrait de l'image :
  /// ni l'un ni l'autre n'a de place dans la numérotation des pistes du
  /// fichier, par laquelle le contrôleur retrouve leur langue.
  final bool isContainerStream;
}

class OnyxAppleVideoSize {
  OnyxAppleVideoSize({required this.width, required this.height});

  final int width;
  final int height;
}

/// Un instantané complet de l'état du lecteur.
///
/// Un seul objet plutôt qu'un événement par propriété, comme sur Android :
/// l'appelant n'a qu'un état à réconcilier.
class OnyxApplePlayerStatus {
  OnyxApplePlayerStatus({
    required this.playerId,
    required this.state,
    required this.isPlaying,
    required this.positionMs,
    required this.durationMs,
    required this.bufferedPositionMs,
    required this.audioTracks,
    required this.subtitleTracks,
    required this.videoFormat,
    required this.firstFrameShown,
    this.videoSize,
    this.pixelAspectRatio,
    this.selectedAudioTrackId,
    this.selectedSubtitleTrackId,
    this.errorKind,
    this.errorMessage,
    this.videoRoute,
  });

  final int playerId;
  final OnyxApplePlaybackState state;

  /// L'image avance réellement, distinct de « on lui a demandé de lire ».
  final bool isPlaying;

  final int positionMs;

  /// 0 tant que la sonde du conteneur n'a pas répondu.
  final int durationMs;

  final int bufferedPositionMs;

  /// Null tant que la sonde n'a pas donné les dimensions.
  final OnyxAppleVideoSize? videoSize;

  /// Les pixels non carrés d'un DVD ou d'un MPEG-2 anamorphosé. Null quand ils
  /// sont carrés.
  final double? pixelAspectRatio;

  final List<OnyxAppleTrack> audioTracks;
  final List<OnyxAppleTrack> subtitleTracks;
  final String? selectedAudioTrackId;
  final String? selectedSubtitleTrackId;

  /// Ce que l'écran présente : `sdr`, `hdr10`, `hdr10plus`, `dolbyvision`,
  /// `hlg`. Déjà ramené à ce que l'écran sait faire — un Dolby Vision sur un
  /// écran HDR10 se lit `hdr10`.
  final String videoFormat;

  final OnyxApplePlayerErrorKind? errorKind;
  final String? errorMessage;

  /// Le chemin vidéo du moteur (`loopback`, `software`, `remoteBypass`,
  /// `none`…). Sur `software`, il n'y a pas d'`AVPlayer`.
  final String? videoRoute;

  /// La première image de ce média est à l'écran, lecture lancée ou non.
  ///
  /// Le verrou du moteur (`hasFirstFrameReadyForDisplay`), remis à faux à
  /// chaque ouverture. L'app s'en sert pour lever son cache à l'image même,
  /// sans attendre que l'horloge ait avancé : la couche vidéo tient une image
  /// avant que la réserve ne laisse partir la lecture.
  final bool firstFrameShown;
}

/// Ce que la puce de cet appareil décode en matériel, pour décider avant
/// d'ouvrir un fichier s'il vaut mieux le demander transcodé au serveur.
///
/// Une Apple TV HD (puce A8) n'a pas de décodeur HEVC : AetherEngine y décode
/// en logiciel, ce qu'une puce de 2014 ne tient pas en temps réel.
class OnyxAppleDeviceCapabilities {
  OnyxAppleDeviceCapabilities({required this.hardwareHevc});

  /// `VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)`.
  final bool hardwareHevc;
}

/// Un sous-titre image, placé en fractions (0 à 1) du canevas du disque.
///
/// Le canevas n'est pas toujours l'image : un film rogné de ses bandes garde
/// des PGS écrits pour 1920×1080. Sa taille voyage avec, et c'est Dart, qui
/// sait où est l'image à l'écran, qui ramène l'un à l'autre.
class OnyxAppleSubtitleBitmap {
  OnyxAppleSubtitleBitmap({
    required this.png,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.canvasWidth,
    required this.canvasHeight,
  });

  final Uint8List png;
  final double left;
  final double top;
  final double width;
  final double height;

  /// La taille du canevas en pixels ; 0 quand le moteur ne la connaît pas, et
  /// le canevas se confond alors avec l'image.
  final double canvasWidth;
  final double canvasHeight;
}

/// Ce qu'il faut afficher comme sous-titres à cet instant.
///
/// Un flux à part du statut : il ne change qu'à chaque réplique, et une image
/// PGS n'a rien à faire dans un événement qui part quatre fois par seconde.
class OnyxAppleSubtitleFrame {
  OnyxAppleSubtitleFrame({
    required this.playerId,
    required this.lines,
    required this.bitmaps,
  });

  final int playerId;

  /// Les répliques texte, à peindre par la couche de sous-titres de l'app
  /// pour garder le même habillage partout.
  final List<String> lines;
  final List<OnyxAppleSubtitleBitmap> bitmaps;
}

/// Ce qu'AetherEngine sait dire de la lecture en cours, pour le journal.
class OnyxApplePlaybackStats {
  OnyxApplePlaybackStats({
    this.droppedFrames,
    this.observedFps,
    this.containerFps,
    this.videoCodec,
    this.videoDecoder,
    this.audioDecoder,
    this.videoBitrate,
    this.averageBitrateMbps,
    this.route,
    this.audioDelivery,
    this.container,
    this.sourceBitsPerSecond,
  });

  final int? droppedFrames;
  final double? observedFps;
  final double? containerFps;
  final String? videoCodec;
  final String? videoDecoder;
  final String? audioDecoder;

  /// Ce que le conteneur déclare, en bits par seconde.
  final int? videoBitrate;

  /// Ce qui a réellement transité depuis l'ouverture.
  final double? averageBitrateMbps;

  /// Le chemin qui sert la lecture : `loopback` (AVPlayer sur un remux local),
  /// `software` (décodage FFmpeg), `remoteBypass` (HLS du serveur lu tel
  /// quel). C'est la première chose à savoir d'une lecture qui chauffe.
  final String? route;

  /// `streamCopy`, `bridged`, `decoded`… : l'audio est-il passé tel quel.
  final String? audioDelivery;
  final String? container;

  /// Ce que le moteur a tiré du serveur pendant la dernière seconde. Null sur
  /// une session HLS, qu'AVPlayer télécharge lui-même, et tant que rien n'est
  /// mesuré.
  final int? sourceBitsPerSecond;
}

/// La fenêtre d'image dans l'image, quand le système l'ouvre ou la referme.
///
/// Le système décide seul du moment (geste d'accueil), donc c'est le natif qui
/// raconte, pas Dart qui demande. Voir l'ADR-0012.
class OnyxApplePictureInPicture {
  OnyxApplePictureInPicture({
    required this.playerId,
    required this.active,
    required this.closed,
  });

  final int playerId;

  /// Vrai tant que le film joue dans la petite fenêtre.
  final bool active;

  /// Vrai quand la fenêtre a été fermée au lieu d'être restaurée : le film n'a
  /// plus d'endroit où jouer, le natif l'a déjà mis en pause.
  final bool closed;
}

/// Ce que la carte « À l'écoute » montre du média (écran verrouillé, centre de
/// contrôle). La position, la durée et la vitesse viennent du moteur.
class OnyxAppleNowPlayingInfo {
  OnyxAppleNowPlayingInfo({required this.title, this.subtitle, this.artwork});

  /// Le film, ou la série pour un épisode.
  final String title;

  /// L'épisode (code et titre), sous le titre.
  final String? subtitle;

  /// L'affiche, encodée (JPEG, PNG). Décodée une fois côté natif.
  final Uint8List? artwork;
}

/// Une commande reçue de l'écran verrouillé, du centre de contrôle ou des
/// écouteurs.
enum OnyxAppleRemoteCommandKind {
  play,
  pause,
  togglePlayPause,

  /// Un saut relatif de [OnyxAppleRemoteCommand.seconds], négatif en arrière.
  skip,

  /// Une position absolue, en secondes : la barre de la carte.
  seekTo,
}

class OnyxAppleRemoteCommand {
  OnyxAppleRemoteCommand({
    required this.playerId,
    required this.kind,
    this.seconds,
  });

  final int playerId;
  final OnyxAppleRemoteCommandKind kind;
  final double? seconds;
}

@HostApi()
abstract class OnyxApplePlayerApi {
  /// Crée un lecteur et rend son identifiant. La vue s'y rattache par cet
  /// identifiant, ce qui permet d'ouvrir un média avant que la vue n'existe
  /// et de survivre à sa reconstruction.
  int create();

  /// Détruit le lecteur. Sans appel, AetherEngine garde sa connexion, son
  /// serveur local et son décodeur pour toute la vie du processus.
  void release(int playerId);

  /// Charge [url] (le fichier du serveur, un fichier téléchargé ou une
  /// session HLS) en se plaçant à [startPositionMs] dans le même geste.
  ///
  /// Rend la main tout de suite : l'ouverture et ses pannes arrivent par le
  /// flux d'état, comme sur Android.
  ///
  /// [audioStreamIndex] est la piste à charger d'emblée, par son index de flux
  /// dans le conteneur ; null laisse les langues préférées choisir. Sans effet
  /// sur une session HLS.
  void open(
    int playerId,
    String url,
    int startPositionMs,
    bool play,
    int? audioStreamIndex,
  );

  /// Garde en mémoire le début et l'index de [url], que la prochaine ouverture
  /// de cette même URL reprendra. Aucun lecteur ni décodeur n'est pris. Une
  /// seule URL à la fois : la suivante remplace la précédente.
  void preload(String url, int headBytes);

  /// Rend ce que [preload] a gardé pour [url]. Sans effet si une autre URL a
  /// pris sa place.
  void cancelPreload(String url);

  void play(int playerId);

  void pause(int playerId);

  void seekTo(int playerId, int positionMs);

  /// Décharge le média sans détruire le lecteur.
  void stop(int playerId);

  void setVolume(int playerId, double volume);

  void setRate(int playerId, double rate);

  /// Le cadrage de l'image dans la vue. Tient d'une ouverture à l'autre.
  void setVideoFit(int playerId, OnyxAppleVideoFit fit);

  /// Quelle langue audio charger d'emblée, la plus probable en premier. Posé
  /// avant l'ouverture : après, changer de piste reconstruit la session
  /// (une demi-seconde d'image noire).
  void setPreferredAudioLanguages(int playerId, List<String> priorities);

  void selectAudioTrack(int playerId, String trackId);

  /// Une piste de sous-titres du média, ou aucune si [trackId] est nul.
  void selectSubtitleTrack(int playerId, String? trackId);

  /// Pose (ou retire, avec null) le WebVTT que le serveur a produit.
  void setExternalSubtitle(
    int playerId,
    String? vttContent,
    String? language,
    String? title,
  );

  /// L'état à cet instant, pour s'amorcer sans attendre le premier événement.
  OnyxApplePlayerStatus status(int playerId);

  OnyxApplePlaybackStats stats(int playerId);

  /// Si l'appareil sait faire l'image dans l'image (iPhone et iPad ; ni Mac, ni
  /// Apple TV, où le lecteur n'en a pas l'usage).
  bool supportsPictureInPicture();

  /// Ce que la puce décode en matériel. Ne dépend d'aucun lecteur.
  OnyxAppleDeviceCapabilities deviceCapabilities();

  /// Arme ou désarme la fenêtre pour ce lecteur. Armée, le système l'ouvre de
  /// lui-même quand l'utilisateur quitte l'app en cours de film : iOS ne
  /// laisse pas l'app la demander après coup, comme Android.
  void setPictureInPictureArmed(int playerId, bool armed);

  /// Ce que la carte « À l'écoute » montre de ce lecteur, sur iPhone et iPad.
  /// Posé, les commandes de la carte arrivent par [remoteCommandReceived] au
  /// lieu d'agir seules sur le moteur ; null le retire. Sans effet sur Mac et
  /// Apple TV.
  void setNowPlaying(int playerId, OnyxAppleNowPlayingInfo? info);
}

@EventChannelApi()
abstract class OnyxApplePlayerEventApi {
  /// Un flux unique pour tous les lecteurs ; [OnyxApplePlayerStatus.playerId]
  /// dit lequel.
  OnyxApplePlayerStatus statusChanged();

  /// Les sous-titres à afficher, à chaque changement de réplique.
  OnyxAppleSubtitleFrame subtitlesChanged();

  /// L'ouverture et la fermeture de la fenêtre d'image dans l'image.
  OnyxApplePictureInPicture pictureInPictureChanged();

  /// Les commandes de la carte « À l'écoute », pour un lecteur qui en a posé
  /// une ([OnyxApplePlayerApi.setNowPlaying]).
  OnyxAppleRemoteCommand remoteCommandReceived();

  /// Le journal d'AetherEngine, par paquets de lignes, pour le journal par
  /// lecture de l'app (ADR-0026). Les secrets (ticket de lecture) y sont
  /// déjà masqués.
  List<String> engineLog();
}
