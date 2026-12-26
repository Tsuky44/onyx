part of '../api_client.dart';

/// Les serveurs pairs : leur découverte côté utilisateur
/// (`GET /api/peers/suggested`) et leur gestion côté administrateur.
mixin _PeersEndpoints {
  Dio get _dio;

  /// Serveurs pairs mutuellement acceptés par le serveur actif. Rend une liste
  /// vide sur un serveur plus ancien ou hors ligne, afin de ne jamais bloquer
  /// la saisie manuelle d'une adresse.
  Future<List<SuggestedPeerServer>> getSuggestedPeerServers() async {
    try {
      final ping = await _dio.get('/api/ping');
      final info = ServerCapabilities.tryParse(ping.data);
      if (info == null || !info.supports(ServerCapabilities.suggestedPeers)) {
        return const [];
      }
      final response = await _dio.get('/api/peers/suggested');
      if (response.data is! List) return const [];
      return (response.data as List)
          .whereType<Map>()
          .map((e) => SuggestedPeerServer.fromJson(Map<String, dynamic>.from(e)))
          .where((p) => p.url.trim().isNotEmpty)
          .toList();
    } catch (_) {
      // Un serveur plus ancien ou momentanément injoignable ne bloque pas
      // l'ajout manuel d'un serveur.
      return const [];
    }
  }

  // Côté administrateur : les serveurs liés au serveur actif.

  Future<List<PeerServer>> getPeerServers() async {
    final response = await _dio.get('/api/peers');
    return (response.data as List)
        .map((e) => PeerServer.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<PeerServer> approvePeerServer(int id) async {
    final response = await _dio.post('/api/peers/$id/approve');
    return PeerServer.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  Future<PeerServer> updatePeerServerUrl(int id, String url) async {
    final response = await _dio.put('/api/peers/$id', data: {'url': url});
    return PeerServer.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  Future<void> removePeerServer(int id) async {
    await _dio.delete('/api/peers/$id');
  }
}
