part of 'use_player_controller.dart';

/// Le passage à l'épisode suivant sans attente : ce que cette lecture avance
/// pour la suivante, et ce qu'elle reprend de la précédente.
/// Voir l'ADR 2026-12-28-tsuky-l-episode-suivant-se-precharge-au-generique.
extension PlayerControllerStandby on PlayerController {
  /// Ce qui doit rester d'avance au film en cours pour partager la ligne.
  static const _spareAhead = Duration(seconds: 10);

  /// La ligne peut servir à autre chose : le film en cours a de l'avance, ou
  /// tient déjà jusqu'à sa fin.
  bool get canPrepareNext {
    if (_disposed || !hasFirstFrame || isBuffering) return false;
    if (_localFilePath != null) return true;
    final left = duration - position - const Duration(seconds: 1);
    final ahead = session.bufferedAhead;
    return ahead >= _spareAhead || ahead >= left;
  }

  /// Avance l'ouverture de [mediaId], avec les choix de cette lecture.
  PreparedPlayback prepareNext(int mediaId) {
    final api = _apiClient!;
    final localPath = api.isGuest ? null : localPlaybackPath(mediaId);
    final prepared = PreparedPlayback(
      mediaId: mediaId,
      accountId: api.accountId,
      access: localPath == null ? api.openPlaybackAccess(mediaId) : null,
      tracks: _loadTracks(api, mediaId, local: localPath != null),
    );
    unawaited(_prepareEngine(prepared, api, localPath).catchError((Object e) {
      debugPrint('Player: préparation de la suite interrompue: '
          '${redactPlaybackDiagnostic(e)}');
    }));
    return prepared;
  }

  /// Le moteur n'ouvre d'avance qu'un fichier qu'il lira tel quel : si le
  /// serveur transcode déjà, ou devra le faire, ces octets seraient perdus.
  Future<void> _prepareEngine(
      PreparedPlayback prepared, ApiClient api, String? localPath) async {
    if (_hlsOnly || currentQuality != null) return;
    final engine = createEngineStandby();
    if (engine == null) return;
    final preferences = exportPreferences();
    final defaultLang = await _loadDefaultAudioLang();
    final tracks = await prepared.tracks;
    if (tracks == null || !_opensAsIs(tracks, preferences, defaultLang)) return;
    final access = await prepared.access;
    if (prepared.isDiscarded) return;
    await prepared.openWith(
      engine,
      localPath ?? api.getStreamUrl(prepared.mediaId, access: access),
      audioPriorities: PlayerControllerTracks._alangPriorities(
          preferences.audioLang ?? defaultLang),
    );
  }

  bool _opensAsIs(MediaTracks tracks, PlayerPlaybackPreferences preferences,
      String? defaultLang) {
    final capabilities = PlaybackCapabilitiesResolver.current;
    if (serverQualityForUndecodableVideo(capabilities, tracks.video) != null) {
      return false;
    }
    // Sa sortie se choisit à l'arrivée des pistes, écran ouvert.
    if (tracks.video?.needsDolbyVision ?? false) return false;
    if (tracks.audio.isEmpty) return true;
    final index =
        preferences.audioIndexIn(tracks.audio, defaultLang: defaultLang);
    return index < tracks.audio.length &&
        capabilities.decodesInDirectPlay(tracks.audio[index].codec);
  }

  /// La préparation reçue, si elle vaut pour [mediaId] sur ce serveur.
  PreparedPlayback? _preparedFor(int mediaId, ApiClient api) {
    final prepared = _prepared;
    if (prepared == null || prepared.matches(mediaId, api.accountId)) {
      return prepared;
    }
    prepared.discard();
    return null;
  }

  /// Le ticket préparé, ou un neuf si le sien n'est jamais venu.
  Future<PlaybackAccess> _accessFrom(
      PreparedPlayback? prepared, ApiClient api, int mediaId) async {
    final early = prepared?.takeAccess();
    if (early == null) return api.openPlaybackAccess(mediaId);
    try {
      return await early;
    } catch (_) {
      // Refusé ou perdu pendant le générique : on redemande maintenant.
      return api.openPlaybackAccess(mediaId);
    }
  }

  /// Ce qu'un moteur déjà ouvert a annoncé avant qu'on ne l'écoute.
  void _catchUpWithOpenSession() {
    if (!_sessionPreopened) return;
    _mark('loaded');
    duration = session.duration;
    final aspect = session.videoParams.aspect;
    if (aspect == null || aspect <= 0) return;
    videoAspectRatio = aspect;
    _videoParamsReady = true;
  }
}
