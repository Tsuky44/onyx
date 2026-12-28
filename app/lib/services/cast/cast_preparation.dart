import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/media_subtitle_track.dart';
import '../../models/media_tracks.dart';
import '../api_client.dart';
import '../media_tracks_cache.dart';
import '../playback_access.dart';
import '../playback_preferences_storage.dart';
import 'cast_profile.dart';
import 'cast_receiver.dart';

/// Les pistes d'une diffusion : celles du fichier, et celles qu'on y lit.
@immutable
class CastChoices {
  const CastChoices({this.tracks, this.audioIndex = 0, this.subtitle});

  /// Null quand le serveur ne les a pas données : la diffusion part alors sur
  /// la première piste audio et sans sous-titres, mieux qu'aucune image.
  final MediaTracks? tracks;
  final int audioIndex;
  final MediaSubtitleTrack? subtitle;
}

/// Ouvre la session HLS que lira un téléviseur de sorte [kind].
///
/// [compatible] : ce que lisent tous les écrans ([CastProfile.capabilities]).
Future<HlsSession> openCastSession(
  ApiClient api,
  int mediaId, {
  required CastKind kind,
  required int startSeconds,
  required int audioIndex,
  required MediaSubtitleTrack? subtitle,
  required PlaybackAccess access,
  bool compatible = false,
}) =>
    api.startHlsSession(
      mediaId,
      CastProfile.quality(kind, compatible: compatible),
      startSeconds: startSeconds,
      audioIndex: audioIndex,
      burnSubtitleIndex:
          (subtitle?.image ?? false) ? subtitle!.typedIndex : -1,
      access: access,
      capabilities: CastProfile.capabilities(kind, compatible: compatible),
      purge: false,
    );

/// Ce qu'une diffusion attend du serveur, demandé avant que le téléviseur ne
/// soit choisi : les pistes et le ticket dès l'ouverture de la feuille, la
/// session HLS dès que la liste AirPlay s'ouvre. Le temps passé à choisir
/// l'écran est celui que le film ne fera plus attendre.
///
/// [CastPlayback.start] prend ce qui est prêt et demande le reste. Ce qui n'a
/// pas servi se rend par [dispose].
class CastPreparation {
  CastPreparation({
    required this.api,
    required this.mediaId,
    this.audioIndex,
    this.subtitleLang,
  });

  final ApiClient api;
  final int mediaId;

  /// La piste du lecteur, ou null pour la langue préférée.
  final int? audioIndex;
  final String? subtitleLang;

  /// L'écart admis entre la seconde de la session préparée et celle où on en
  /// est : le film continue derrière la feuille, et le revoir quelques
  /// secondes vaut mieux qu'attendre une session neuve.
  static const int maxRewindSeconds = 15;

  /// Au-delà, le serveur a pu fermer la session (cinq minutes sans lecture).
  static const Duration maxAge = Duration(minutes: 3);

  Future<MediaTracks?>? _tracks;
  Future<PlaybackAccess?>? _access;
  bool _accessTaken = false;
  _PreparedSession? _session;
  bool _disposed = false;

  /// Demande les pistes et le ticket, une seule fois. Le ticket réveille aussi
  /// le disque où dort le film.
  void warm() {
    _tracks ??= loadTracks(api, mediaId);
    _access ??= _openAccess();
  }

  static Future<MediaTracks?> loadTracks(ApiClient api, int mediaId) async {
    try {
      return await MediaTracksCache.load(api, mediaId);
    } catch (error) {
      debugPrint('CastPreparation: tracks: $error');
      return null;
    }
  }

  Future<PlaybackAccess?> _openAccess() async {
    try {
      return await api.openPlaybackAccess(mediaId, forCast: true);
    } catch (error) {
      // La diffusion le redemandera, et dira alors pourquoi il est refusé.
      debugPrint('CastPreparation: ticket: $error');
      return null;
    }
  }

  Future<CastChoices> choose(CastKind kind) async {
    final tracks = await (_tracks ??= loadTracks(api, mediaId));
    final audio = audioIndex ??
        PlaybackPreferencesStorage.pickAudioIndex(tracks?.audio ?? const [],
            await PlaybackPreferencesStorage().loadDefaultAudioLang());
    MediaSubtitleTrack? subtitle;
    if (subtitleLang != null) {
      for (final track
          in CastProfile.subtitles(kind, tracks?.subtitles ?? const [])) {
        if (track.lang == subtitleLang) subtitle = track;
      }
    }
    return CastChoices(tracks: tracks, audioIndex: audio, subtitle: subtitle);
  }

  /// Ouvre d'avance la session d'un téléviseur de sorte [kind], et rend
  /// l'adresse à charger, ou null si le serveur ne l'a pas donnée.
  Future<String?> openSession(CastKind kind, int startSeconds) async {
    if (_disposed || _accessTaken) return null;
    var session = _session;
    if (session == null || !session.fits(kind, startSeconds)) {
      unawaited(_dropSession());
      session = _PreparedSession(
          kind, startSeconds, _openHls(kind, startSeconds));
      _session = session;
    }
    return (await session.opened)?.masterUrl;
  }

  Future<HlsSession?> _openHls(CastKind kind, int startSeconds) async {
    try {
      warm();
      final choices = await choose(kind);
      final access = await _access;
      if (_disposed || access == null) return null;
      return await openCastSession(
        api,
        mediaId,
        kind: kind,
        startSeconds: startSeconds,
        audioIndex: choices.audioIndex,
        subtitle: choices.subtitle,
        access: access,
      );
    } catch (error) {
      debugPrint('CastPreparation: session: $error');
      return null;
    }
  }

  /// Donne le ticket à la diffusion, qui le rendra elle-même.
  Future<PlaybackAccess?> takeAccess() {
    // Une nouvelle tentative après un échec : la première a rendu son ticket.
    if (_accessTaken) _access = _openAccess();
    warm();
    _accessTaken = true;
    return _access!;
  }

  /// Donne la session préparée si elle convient encore ; sinon la ferme.
  Future<HlsSession?> takeSession(CastKind kind, int startSeconds) async {
    final session = _session;
    if (session == null) return null;
    if (!session.fits(kind, startSeconds)) {
      unawaited(_dropSession());
      return null;
    }
    _session = null;
    return session.opened;
  }

  Future<void> _dropSession() async {
    final session = _session;
    _session = null;
    final opened = await session?.opened;
    if (opened == null) return;
    await api.destroyHlsSession(mediaId, opened.sessionId,
        access: await _access);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _dropSession();
    if (!_accessTaken) await (await _access)?.close();
  }
}

class _PreparedSession {
  _PreparedSession(this.kind, this.startSeconds, this.opened);

  final CastKind kind;
  final int startSeconds;
  final Future<HlsSession?> opened;
  final DateTime _askedAt = DateTime.now();

  bool fits(CastKind kind, int startSeconds) {
    final ahead = startSeconds - this.startSeconds;
    return kind == this.kind &&
        ahead >= 0 &&
        ahead <= CastPreparation.maxRewindSeconds &&
        DateTime.now().difference(_askedAt) < CastPreparation.maxAge;
  }
}
