part of '../api_client.dart';

/// « Des idées pour ce soir » (ADR 2026-12-25-fytroz-une-idee-pour-ce-soir).
mixin _TonightEndpoints {
  Dio get _dio;

  /// Les idées du jour. Vide quand le serveur n'en a pas — ou n'annonce pas
  /// `tonight` : il n'a alors pas la route.
  Future<List<TonightIdea>> getTonight() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    if (info == null || !info.supports(ServerCapabilities.tonight)) {
      return const [];
    }
    final response = await _dio.get('/api/tonight');
    return TonightIdea.listFromResponse(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Écarte [mediaId], une idée affichée, et rend les idées : une autre a pris
  /// sa place. [seen] : le titre rejoint d'abord l'historique, une série avec
  /// tous ses épisodes.
  Future<List<TonightIdea>> nextTonight(int mediaId,
      {bool seen = false}) async {
    final response = await _dio.post('/api/tonight/next',
        data: {'media_id': mediaId, if (seen) 'seen': true});
    return TonightIdea.listFromResponse(
        Map<String, dynamic>.from(response.data as Map));
  }
}
