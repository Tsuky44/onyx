part of '../api_client.dart';

/// Les sagas (ADR 2026-12-30-fytroz-la-saga-dans-la-recherche).
mixin _CollectionEndpoints {
  Dio get _dio;

  /// Le serveur actif sait-il trouver les sagas d'une recherche et les
  /// compléter avec l'assistant ?
  Future<bool> supportsCollections() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.collections);
  }

  /// Le serveur actif sait-il demander d'un coup les titres d'une saga ?
  Future<bool> supportsCollectionRequest() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.collectionRequest);
  }

  /// Demande les titres de la saga que le serveur n'a pas. Même délai que
  /// `requestWatchList` : le serveur parle au compagnon titre par titre.
  Future<WatchListRequestResult> requestCollection(
      int collectionTmdbId, SagaRequestScope scope) async {
    final response = await _dio.post(
      '/api/collection/$collectionTmdbId/request',
      data: {'scope': scope.wire},
      options: Options(extra: const {
        ApiClient.receiveTimeoutKey: Duration(minutes: 5),
      }),
    );
    return WatchListRequestResult.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Une saga et tous ses films, dans leur ordre de sortie (identifiant TMDB).
  Future<CollectionDetails> getCollectionDetails(int collectionTmdbId) async {
    final response = await _dio.get('/api/collection/$collectionTmdbId');
    return CollectionDetails.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Les sagas qui répondent à [query], la plus proche d'abord.
  Future<List<CollectionMatch>> searchCollections(String query) async {
    final response = await _dio
        .get('/api/collections', queryParameters: {'query': query});
    return [
      for (final match in (response.data as Map)['collections'] as List)
        CollectionMatch.fromJson(Map<String, dynamic>.from(match as Map)),
    ];
  }

  /// Demande à l'assistant ce qui entoure la saga. Le serveur garde la réponse
  /// pour tous les comptes. Même délai que `askListAssistant`.
  Future<CollectionExtras> completeCollection(int collectionTmdbId) async {
    final response = await _dio.post(
      '/api/collection/$collectionTmdbId/assistant',
      options: Options(extra: const {
        ApiClient.receiveTimeoutKey: Duration(seconds: 90),
      }),
    );
    return CollectionExtras.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }
}
