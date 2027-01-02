part of '../api_client.dart';

/// Activité, appareils et statistiques.
///
/// Un morceau d'[ApiClient], sorti du fichier pour qu'il reste lisible : les
/// méthodes sont des méthodes d'instance comme avant, et les doublures de test
/// qui étendent [ApiClient] peuvent toujours les surcharger.
mixin _ActivityEndpoints {
  Dio get _dio;

  // ==================== ACTIVITÉ, APPAREILS, STATISTIQUES ====================

  /// Signal de lecture : ce que ce lecteur lit, où il en est, en pause ou non.
  /// Le serveur en tire les lectures en cours du tableau de bord et
  /// l'historique. Voir `server/handlers/activity.go`.
  ///
  /// [pace] dit en plus comment la position avance ; un serveur plus ancien
  /// l'ignore.
  Future<void> reportPlayback({
    required int mediaId,
    required int positionSeconds,
    required int durationSeconds,
    required bool paused,
    required PlayMethod playMethod,
    String quality = '',
    String event = 'progress',
    PlaybackPace? pace,
  }) async {
    await _dio.post('/api/playing', data: {
      'media_id': mediaId,
      'position_seconds': positionSeconds,
      'duration_seconds': durationSeconds,
      'paused': paused,
      'play_method': playMethod.wire,
      if (quality.isNotEmpty) 'quality': quality,
      'event': event,
      ...?pace?.toJson(),
    });
  }

  /// Ce que ce compte lit sur ses autres appareils, pour le reprendre ici.
  Future<List<RemotePlayback>> getMyRemotePlaybacks() async {
    final response = await _dio.get('/api/me/now-playing');
    final data = response.data;
    if (data is! List) return const [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(RemotePlayback.tryParse)
        .whereType<RemotePlayback>()
        .toList();
  }

  /// Jeton qui change dès que la progression du compte change, sur n'importe
  /// quel appareil. Opaque : il se compare au précédent, rien d'autre.
  ///
  /// Avec [since], le serveur garde la requête ouverte jusqu'à ce que le jeton
  /// s'en écarte — une vingtaine de secondes au plus, sous le délai de
  /// réception du client. Voir `server/handlers/progress_revision.go`.
  Future<String> getProgressRevision({
    String? since,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get(
      '/api/progress/revision',
      queryParameters: {if (since != null) 'since': since},
      cancelToken: cancelToken,
    );
    return (response.data as Map<String, dynamic>)['revision'] as String;
  }

  /// Non nul quand la lecture de ce lecteur a été reprise sur un autre
  /// appareil. Voir `server/handlers/playback_handoff.go`.
  Future<PlaybackHandoff?> getPlaybackHandoff() async {
    final response = await _dio.get('/api/playing/handoff');
    final data = response.data;
    if (response.statusCode == 204 || data is! Map<String, dynamic>) {
      return null;
    }
    return PlaybackHandoff.fromJson(data);
  }

  Future<List<NowPlayingSession>> getNowPlaying() async {
    final response = await _dio.get('/api/admin/activity');
    return (response.data as List)
        .map((e) => NowPlayingSession.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Le serveur tient une requête ouverte sur les lectures en cours
  /// ([pollLiveActivity]). Un serveur d'avant n'a que [getNowPlaying].
  Future<bool> supportsLiveActivity() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.activityLive);
  }

  /// Les lectures en cours, dès qu'elles changent. Sans [since], tout de
  /// suite ; avec, le serveur garde la requête jusqu'à ce que la révision s'en
  /// écarte, une dizaine de secondes au plus. Voir
  /// `server/handlers/activity_live.go`.
  Future<LiveActivity> pollLiveActivity({
    String? since,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get(
      '/api/admin/activity/live',
      queryParameters: {if (since != null) 'since': since},
      cancelToken: cancelToken,
    );
    return LiveActivity.fromJson(response.data as Map<String, dynamic>);
  }

  /// Le journal des connexions, la plus récente d'abord. Seulement devant un
  /// serveur qui annonce qui est en ligne ([LiveActivity.online]). Voir
  /// `server/handlers/presence.go`.
  Future<List<AppVisit>> getAppVisits({int limit = 20}) async {
    final response = await _dio.get(
      '/api/admin/visits',
      queryParameters: {'limit': limit},
    );
    return (response.data as List)
        .map((e) => AppVisit.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Le serveur filtre l'historique et dit comment chaque lecture s'est
  /// passée. Un serveur d'avant ne connaît que le filtre par compte.
  Future<bool> supportsHistoryDetails() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.historyDetails);
  }

  /// Les lectures, de la plus récente à la plus ancienne. [filter] demande
  /// [supportsHistoryDetails] ; [userId] marche partout.
  Future<List<PlaybackHistoryEntry>> getPlaybackHistory({
    int limit = 50,
    int? beforeId,
    int? userId,
    HistoryFilter? filter,
  }) async {
    final response = await _dio.get('/api/admin/history', queryParameters: {
      ...?filter?.toQuery(),
      'limit': limit,
      if (beforeId != null) 'before_id': beforeId,
      if (userId != null) 'user_id': userId,
    });
    return (response.data as List)
        .map((e) => PlaybackHistoryEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Les appareils à proposer et le nombre de lectures à problème, sous les
  /// filtres déjà posés.
  Future<HistoryFacets> getHistoryFacets(HistoryFilter filter) async {
    final response = await _dio.get('/api/admin/history-filters',
        queryParameters: filter.toQuery());
    return HistoryFacets.fromJson(response.data as Map<String, dynamic>);
  }

  /// Combien de comptes ont lancé le titre de cette lecture, combien de fois
  /// et combien de temps.
  Future<HistoryTitleStats> getHistoryTitleStats(int historyId) async {
    final response = await _dio.get('/api/admin/history/$historyId/title');
    return HistoryTitleStats.fromJson(response.data as Map<String, dynamic>);
  }

  Future<void> clearPlaybackHistory() async {
    await _dio.delete('/api/admin/history');
  }

  /// Envoie le journal de la lecture en cours.
  ///
  /// Le serveur le rattache à la séance ouverte pour cette session, donc
  /// l'appel doit précéder le signal d'arrêt. Un serveur plus ancien n'a pas
  /// cette route : l'appelant traite l'échec comme sans conséquence, une
  /// lecture ne dépend pas de son journal.
  ///
  /// Rien à filtrer ici quand le serveur a coupé la conservation : le réglage
  /// vit derrière `manage_settings`, qu'un compte ordinaire n'a pas, donc ce
  /// client ne peut pas le connaître. C'est le serveur qui écarte la tranche,
  /// par un 204 — la seule place où la réponse est sûre.
  ///
  /// Rend la ligne d'historique qui a reçu la tranche, ou null quand le serveur
  /// ne l'a pas rangée (conservation coupée, séance inconnue). Le client la
  /// renvoie en [historyId] aux envois suivants : c'est ce qui les rattache à
  /// la bonne lecture quand la séance est déjà fermée.
  Future<int?> uploadPlaybackLogs(
    List<LogEntry> lines, {
    Map<String, dynamic>? stats,
    int? historyId,
  }) async {
    if (lines.isEmpty && stats == null) return null;
    final response = await _dio.post('/api/playing/logs', data: {
      if (historyId != null) 'history_id': historyId,
      'lines': [
        for (final line in lines)
          {
            'at': line.time.toUtc().toIso8601String(),
            'level': line.level == LogLevel.error ? 'error' : 'info',
            'message': line.message,
          },
      ],
      if (stats != null) 'stats': stats,
    });
    final data = response.data;
    return data is Map && data['history_id'] is int
        ? data['history_id'] as int
        : null;
  }

  /// Ce qu'une lecture passée a enregistré. Vide pour une lecture faite par un
  /// client qui n'envoyait pas encore son journal.
  Future<PlaybackLogs> getPlaybackLogs(int historyId) async {
    final response = await _dio.get('/api/admin/history/$historyId/logs');
    return PlaybackLogs.fromJson(response.data as Map<String, dynamic>);
  }

  /// Tous les journaux de lecture dans une archive ZIP, ou ceux d'un compte
  /// avec [userId]. Les dates des noms de fichier suivent le fuseau de cet
  /// appareil. Voir `server/handlers/playback_logs_export.go`.
  Future<Uint8List> downloadPlaybackLogsZip({int? userId}) async {
    final response = await _dio.get<List<int>>(
      '/api/admin/playback-logs.zip',
      queryParameters: {
        'tz_offset': DateTime.now().timeZoneOffset.inMinutes,
        if (userId != null) 'user_id': userId,
      },
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data ?? const []);
  }

  /// Statistiques du serveur entier, ou d'un compte avec [userId]. Les jours
  /// sont découpés dans le fuseau de cet appareil.
  Future<PlaybackStats> getPlaybackStats({int days = 30, int? userId}) async {
    final response = await _dio.get('/api/admin/stats', queryParameters: {
      'days': days,
      'tz_offset': DateTime.now().timeZoneOffset.inMinutes,
      if (userId != null) 'user_id': userId,
    });
    return PlaybackStats.fromJson(response.data as Map<String, dynamic>);
  }

  /// Les statistiques du compte connecté (« Mes stats »). [allTime] couvre
  /// tout son historique, et [days] est alors ignoré.
  Future<PlaybackStats> getMyPlaybackStats(
      {int days = 30, bool allTime = false}) async {
    final response = await _dio.get('/api/me/stats', queryParameters: {
      'days': days,
      if (allTime) 'all': 1,
      'tz_offset': DateTime.now().timeZoneOffset.inMinutes,
    });
    return PlaybackStats.fromJson(response.data as Map<String, dynamic>);
  }

  Future<List<ConnectedDevice>> getMyDevices() async {
    final response = await _dio.get('/api/me/devices');
    return (response.data as List)
        .map((e) => ConnectedDevice.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> revokeMyDevice(int id) async {
    await _dio.delete('/api/me/devices/$id');
  }

  Future<List<ConnectedDevice>> getAllDevices() async {
    final response = await _dio.get('/api/admin/devices');
    return (response.data as List)
        .map((e) => ConnectedDevice.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> revokeAnyDevice(int id) async {
    await _dio.delete('/api/admin/devices/$id');
  }

  Future<ServerInfo> getServerInfo() async {
    final response = await _dio.get('/api/admin/server');
    return ServerInfo.fromJson(response.data as Map<String, dynamic>);
  }
}
