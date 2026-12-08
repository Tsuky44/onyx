import 'package:flutter/foundation.dart';

/// Ce qu'un téléviseur sans Onyx sait faire d'une lecture que le téléphone lui
/// envoie : un Chromecast (Google Cast) ou une Apple TV (AirPlay). Voir l'ADR
/// 2026-12-08-fytroz-diffusion-cast-et-airplay.
///
/// [CastPlayback] ne parle qu'à cette interface : le protocole reste dans son
/// adaptateur (`google_cast_backend_io.dart`, `airplay_receiver.dart`), et
/// les tests en donnent une doublure.
enum CastKind { chromecast, airplay }

/// Un téléviseur trouvé sur le réseau.
@immutable
class CastDevice {
  const CastDevice({required this.id, required this.name, required this.kind});

  final String id;
  final String name;
  final CastKind kind;

  @override
  bool operator ==(Object other) =>
      other is CastDevice && other.id == id && other.kind == kind;

  @override
  int get hashCode => Object.hash(id, kind);
}

/// Une piste de sous-titres texte que le récepteur va chercher lui-même.
@immutable
class CastTextTrack {
  const CastTextTrack(
      {required this.id, required this.url, required this.name, this.language});

  final int id;
  final String url;
  final String name;
  final String? language;
}

/// Ce que le récepteur doit lire.
@immutable
class CastLoad {
  const CastLoad({
    required this.url,
    required this.title,
    this.subtitle,
    this.duration,
    this.textTracks = const [],
    this.activeTextTrack,
    this.fmp4 = false,
    this.resumeData = const {},
  });

  /// La playlist maîtresse d'une session HLS du serveur, ticket compris.
  final String url;
  final String title;
  final String? subtitle;

  /// Ce que dure la session, depuis son début (pas le fichier entier).
  final Duration? duration;
  final List<CastTextTrack> textTracks;
  final int? activeTextTrack;

  /// Segments fMP4 plutôt que MPEG-TS.
  final bool fmp4;

  /// Ce que le récepteur garde avec le média et redonne à une app rouverte
  /// pendant la diffusion (`CastPlayback.adopt`). Un récepteur qui ne sait
  /// rien garder l'ignore.
  final Map<String, Object?> resumeData;
}

enum CastPhase { idle, loading, buffering, playing, paused, ended, failed }

/// L'état du récepteur. [position] compte depuis le début de la session HLS :
/// [CastPlayback] y ajoute l'endroit du fichier où elle commence.
@immutable
class CastReceiverStatus {
  const CastReceiverStatus({
    required this.phase,
    this.position = Duration.zero,
    this.connected = true,
    this.error,
  });

  final CastPhase phase;
  final Duration position;

  /// Faux quand le téléviseur s'est déconnecté (éteint, autre appli lancée,
  /// sortie AirPlay rendue au téléphone).
  final bool connected;
  final String? error;
}

/// Un téléviseur connecté, prêt à lire.
abstract class CastReceiver {
  CastKind get kind;

  /// Le nom du téléviseur, pour l'écran de télécommande.
  String get deviceName;

  Stream<CastReceiverStatus> get statuses;

  /// Lit [load] depuis son début.
  Future<void> load(CastLoad load);

  Future<void> play();

  Future<void> pause();

  /// [position] dans la session en cours.
  Future<void> seek(Duration position);

  /// La piste texte [id] de [CastLoad.textTracks], ou aucune. Rend faux si le
  /// récepteur ne sait pas en changer sans recharger.
  Future<bool> setTextTrack(int? id);

  /// Arrête la lecture et rend le téléviseur.
  Future<void> stop();

  /// Cesse d'écouter le téléviseur, sans toucher à ce qu'il lit.
  Future<void> detach();
}
