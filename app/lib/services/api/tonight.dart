part of '../api_client.dart';

/// « Une idée pour ce soir » (ADR 2026-12-25-fytroz-une-idee-pour-ce-soir).
mixin _TonightEndpoints {
  Dio get _dio;

  /// L'idée du jour, ou null quand le serveur n'en a pas — ou n'annonce pas
  /// `tonight` : il n'a alors pas la route.
  Future<TonightIdea?> getTonight() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    if (info == null || !info.supports(ServerCapabilities.tonight)) return null;
    final response = await _dio.get('/api/tonight');
    return TonightIdea.fromResponse(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Écarte [mediaId], l'idée affichée, et rend la suivante.
  Future<TonightIdea?> nextTonight(int mediaId) async {
    final response =
        await _dio.post('/api/tonight/next', data: {'media_id': mediaId});
    return TonightIdea.fromResponse(
        Map<String, dynamic>.from(response.data as Map));
  }
}
