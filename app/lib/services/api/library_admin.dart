part of '../api_client.dart';

/// Indexation, réglages du serveur et synchronisation Emby.
///
/// Un morceau d'[ApiClient], sorti du fichier pour qu'il reste lisible : les
/// méthodes sont des méthodes d'instance comme avant, et les doublures de test
/// qui étendent [ApiClient] peuvent toujours les surcharger.
mixin _LibraryAdminEndpoints {
  Dio get _dio;

  // ==================== INDEXER API ====================

  Future<void> triggerScan() async {
    await _dio.post("/api/indexer/scan");
  }

  Future<void> triggerMetadataBackfill() async {
    await _dio.post("/api/indexer/metadata/backfill");
  }

  Future<void> triggerRedetectAllMatches() async {
    await _dio.post("/api/indexer/metadata/redetect-all");
  }

  /// Movies and shows that remain unidentified or have incomplete artwork/text.
  /// The server rebuilds this queue from its database on every request.
  Future<List<Media>> getMediaReviewQueue() async {
    final response = await _dio.get("/api/indexer/review");
    final data = response.data as Map<String, dynamic>;
    final items = data["items"] as List? ?? const [];
    return items
        .map((e) => Media.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// L'âge conseillé d'un film ou d'une série, celui qu'un profil enfant doit
  /// avoir atteint pour le voir.
  Future<TitleAge> getTitleAge(int mediaId) async {
    final response = await _dio.get("/api/media/$mediaId/age");
    return TitleAge.fromJson(response.data as Map<String, dynamic>);
  }

  /// Choisit cet âge à la place de TMDB ; null rend la main à TMDB.
  Future<TitleAge> setTitleAge(int mediaId, int? age) async {
    final response =
        await _dio.put("/api/media/$mediaId/age", data: {"manual_age": age});
    return TitleAge.fromJson(response.data as Map<String, dynamic>);
  }

  /// Fetches TMDB poster/overview for a single movie or show.
  Future<Media> enrichMediaMetadata(int mediaId) async {
    final response = await _dio.post("/api/media/$mediaId/metadata/enrich");
    return Media.fromJson(response.data as Map<String, dynamic>);
  }

  Future<Media> redetectMediaMetadata(int mediaId) async {
    final response = await _dio.post("/api/media/$mediaId/metadata/redetect");
    return Media.fromJson(response.data as Map<String, dynamic>);
  }

  /// Re-identifies a movie/show against TMDB to fix a wrong match. Provide a
  /// [title] to search for, or a [tmdbId] to force an exact entry.
  Future<Media> rematchMediaMetadata(
    int mediaId, {
    String? title,
    int? tmdbId,
  }) async {
    final response = await _dio.post(
      "/api/media/$mediaId/metadata/rematch",
      queryParameters: {
        if (title != null && title.trim().isNotEmpty) "title": title.trim(),
        if (tmdbId != null && tmdbId > 0) "tmdb_id": tmdbId,
      },
    );
    return Media.fromJson(response.data as Map<String, dynamic>);
  }

  /// Search TMDB manually for the "fix metadata" poster picker.
  Future<List<TmdbCandidate>> searchTmdb(
    String query, {
    MediaType type = MediaType.movie,
  }) async {
    final response = await _dio.get(
      "/api/tmdb/search",
      queryParameters: {
        "query": query.trim(),
        "type": type == MediaType.show ? "show" : "movie",
      },
    );
    final results = response.data["results"] as List? ?? [];
    return results
        .map((e) => TmdbCandidate.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> triggerSubtitleExtract() async {
    await _dio.post("/api/indexer/subtitles/extract");
  }

  /// Extract subtitles for a single movie or episode.
  ///
  /// [force] (default) re-extracts everything — used by the manual button.
  /// When [force] is false the server only extracts if nothing is registered
  /// yet, which is the cheap "ensure" path used in the background on playback.
  Future<List<MediaSubtitleTrack>> forceMediaSubtitleExtract(
    int mediaId, {
    bool force = true,
  }) async {
    final response = await _dio.post(
      "/api/media/$mediaId/subtitles/extract",
      queryParameters: force ? null : {"force": "false"},
    );
    final subs = response.data["subtitles"] as List? ?? [];
    return subs
        .map((e) => MediaSubtitleTrack.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<IndexerStatus> getIndexerStatus() async {
    final response = await _dio.get("/api/indexer/status");
    return IndexerStatus.fromJson(response.data as Map<String, dynamic>);
  }

  Future<bool> getScanStatus() async {
    final status = await getIndexerStatus();
    return status.isScanning;
  }

  // ==================== SERVER SETTINGS ====================

  Future<ServerSettings> getServerSettings() async {
    final response = await _dio.get('/api/settings');
    return ServerSettings.fromJson(response.data as Map<String, dynamic>);
  }

  /// Le serveur tente de joindre le compagnon de demandes avec l'adresse et la
  /// clé données, ou celles enregistrées quand elles sont vides (ADR-0072).
  /// [service] est celui du formulaire, pas encore enregistré ; sans lui, le
  /// serveur teste celui de ses réglages. Null pour un serveur qui ne sait pas
  /// encore tester.
  Future<MediaHubLinkTest?> testMediaHubLink(
      {String? url, String? apiKey, RequestService? service}) async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    if (info == null || !info.supports(ServerCapabilities.mediaHubLinkTest)) {
      return null;
    }
    final response = await _dio.post('/api/settings/mediahub/test', data: {
      if (url != null && url.isNotEmpty) 'mediahub_url': url,
      if (apiKey != null && apiKey.isNotEmpty) 'mediahub_api_key': apiKey,
      if (service != null) 'request_service': service.wire,
    });
    return MediaHubLinkTest.fromJson(response.data as Map<String, dynamic>);
  }

  /// Le serveur interroge le service de l'assistant avec la clé donnée, ou
  /// celle enregistrée quand elle est vide, et dit les modèles qu'il sert.
  Future<ListAssistantTest> testListAssistant({
    required ListAssistantProvider provider,
    String? apiKey,
    String? model,
  }) async {
    final response = await _dio.post(
      '/api/settings/list-assistant/test',
      data: {
        'provider': provider.wire,
        if (apiKey != null && apiKey.isNotEmpty) 'api_key': apiKey,
        if (model != null && model.isNotEmpty) 'model': model,
      },
      options: Options(extra: const {
        ApiClient.receiveTimeoutKey: Duration(seconds: 60),
      }),
    );
    return ListAssistantTest.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Les modèles qu'un service sert à sa clé enregistrée, sans demande au
  /// modèle (ADR 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause). Null pour
  /// un serveur qui n'a pas cette route.
  Future<ListAssistantTest?> listAssistantModels(
      ListAssistantProvider provider) async {
    try {
      final response = await _dio.get(
        '/api/settings/list-assistant/models',
        queryParameters: {'provider': provider.wire},
      );
      return ListAssistantTest.fromJson(
          Map<String, dynamic>.from(response.data as Map));
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  /// L'état en direct des services de l'assistant, dans l'ordre du
  /// classement (ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services).
  /// Null pour un serveur d'avant le classement, qui n'a pas cette route.
  Future<ListAssistantStatus?> getListAssistantStatus() async {
    try {
      final response = await _dio.get('/api/settings/list-assistant/status');
      return ListAssistantStatus.fromJson(
          Map<String, dynamic>.from(response.data as Map));
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<ServerSettings> updateServerSettings({
    String? mediaHubUrl,
    String? mediaHubApiKey,
    bool clearMediaHubApiKey = false,
    RequestService? requestService,
    String? tmdbApiKey,
    bool clearTmdbApiKey = false,
    String? tmdbLanguage,
    String? fanartApiKey,
    bool clearFanartApiKey = false,
    bool? playbackLogsEnabled,
    bool? playbackStatsEnabled,
    OtpPolicy? otpPolicy,
    bool? tonightEnabled,
    bool? listAssistantEnabled,
    ListAssistantProvider? listAssistantProvider,
    String? listAssistantApiKey,
    bool clearListAssistantApiKey = false,
    String? listAssistantModel,
    ListAssistantAudience? listAssistantAudience,
    List<int>? listAssistantUsers,
    int? listAssistantDailyLimit,
    List<ListAssistantServiceUpdate>? listAssistantServices,
  }) async {
    final response = await _dio.put('/api/settings', data: {
      if (mediaHubUrl != null) 'mediahub_url': mediaHubUrl,
      if (mediaHubApiKey != null) 'mediahub_api_key': mediaHubApiKey,
      if (clearMediaHubApiKey) 'clear_mediahub_api_key': true,
      if (requestService != null) 'request_service': requestService.wire,
      if (tmdbApiKey != null) 'tmdb_api_key': tmdbApiKey,
      if (clearTmdbApiKey) 'clear_tmdb_api_key': true,
      if (tmdbLanguage != null) 'tmdb_language': tmdbLanguage,
      if (fanartApiKey != null) 'fanart_api_key': fanartApiKey,
      if (clearFanartApiKey) 'clear_fanart_api_key': true,
      if (playbackLogsEnabled != null)
        'playback_logs_enabled': playbackLogsEnabled,
      if (playbackStatsEnabled != null)
        'playback_stats_enabled': playbackStatsEnabled,
      if (otpPolicy != null) 'otp_policy': otpPolicy.wire,
      if (tonightEnabled != null) 'tonight_enabled': tonightEnabled,
      if (listAssistantEnabled != null)
        'list_assistant_enabled': listAssistantEnabled,
      if (listAssistantProvider != null)
        'list_assistant_provider': listAssistantProvider.wire,
      if (listAssistantApiKey != null)
        'list_assistant_api_key': listAssistantApiKey,
      if (clearListAssistantApiKey) 'clear_list_assistant_api_key': true,
      if (listAssistantModel != null)
        'list_assistant_model': listAssistantModel,
      if (listAssistantAudience != null)
        'list_assistant_audience': listAssistantAudience.wire,
      if (listAssistantUsers != null)
        'list_assistant_users': listAssistantUsers,
      if (listAssistantDailyLimit != null)
        'list_assistant_daily_limit': listAssistantDailyLimit,
      if (listAssistantServices != null)
        'list_assistant_services': [
          for (final s in listAssistantServices) s.toJson(),
        ],
    });
    return ServerSettings.fromJson(response.data as Map<String, dynamic>);
  }

  // ==================== SYNCHRONISATION EMBY ====================

  /// Le compte Emby lié à ce compte, dont la progression est synchronisée
  /// dans les deux sens par le serveur. Voir `server/handlers/emby_sync.go`.
  Future<EmbyLinkStatus> getEmbyLink() async {
    final response = await _dio.get('/api/me/emby');
    return EmbyLinkStatus.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Le mot de passe ne sert qu'à obtenir un jeton : le serveur ne le garde pas.
  Future<EmbyLinkStatus> linkEmby({
    required String url,
    required String username,
    required String password,
  }) async {
    final response = await _dio.put('/api/me/emby', data: {
      'url': url,
      'username': username,
      'password': password,
    });
    return EmbyLinkStatus.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  Future<EmbyLinkStatus> unlinkEmby() async {
    final response = await _dio.delete('/api/me/emby');
    return EmbyLinkStatus.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Relit Emby et envoie ce qui a changé ici, sans attendre la tâche de fond.
  /// Renvoie le nombre de progressions reçues et envoyées.
  Future<({int pulled, int pushed})> syncEmbyNow() async {
    final response = await _dio.post(
      '/api/me/emby/sync',
      options: Options(receiveTimeout: const Duration(minutes: 5)),
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    return (
      pulled: (data['pulled'] as num?)?.toInt() ?? 0,
      pushed: (data['pushed'] as num?)?.toInt() ?? 0,
    );
  }
}
