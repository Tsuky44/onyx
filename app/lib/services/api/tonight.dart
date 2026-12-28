part of '../api_client.dart';

/// « Des idées pour ce soir » (ADR 2026-12-25-fytroz-une-idee-pour-ce-soir).
mixin _TonightEndpoints {
  Dio get _dio;

  /// Les idées du jour, ou qui les a coupées. Vide quand le serveur n'en a pas,
  /// ou n'annonce pas `tonight` : il n'a alors pas la route.
  Future<TonightAnswer> getTonight() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    if (info == null || !info.supports(ServerCapabilities.tonight)) {
      return const TonightAnswer();
    }
    final response = await _dio.get('/api/tonight');
    return _answer(response.data);
  }

  /// Écarte [mediaId], une idée affichée, et rend les idées : une autre a pris
  /// sa place. [seen] : le titre rejoint d'abord l'historique, une série avec
  /// tous ses épisodes.
  Future<TonightAnswer> nextTonight(int mediaId, {bool seen = false}) async {
    final response = await _dio.post('/api/tonight/next',
        data: {'media_id': mediaId, if (seen) 'seen': true});
    return _answer(response.data);
  }

  /// Coupe ou remet les idées de son propre compte, et rend les idées.
  Future<TonightAnswer> setMyTonight(bool enabled) async {
    final response =
        await _dio.put('/api/me/tonight', data: {'enabled': enabled});
    return _answer(response.data);
  }

  /// Coupe ou remet celles d'un compte, côté administration.
  Future<User> setUserTonight(int userId, bool enabled) async {
    final response =
        await _dio.put('/api/users/$userId/tonight', data: {'enabled': enabled});
    return User.fromJson(response.data as Map<String, dynamic>);
  }

  TonightAnswer _answer(Object? data) =>
      TonightAnswer.fromJson(Map<String, dynamic>.from(data as Map));
}
