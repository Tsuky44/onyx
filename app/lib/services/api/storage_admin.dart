part of '../api_client.dart';

/// Le gestionnaire de stockage de l'administration (ADR-0115), réservé au
/// droit delete_media : lister, détailler, supprimer du disque.
mixin _StorageAdminEndpoints {
  Dio get _dio;

  Future<StorageList> getAdminStorage() async {
    final response = await _dio.get('/api/admin/storage');
    return StorageList.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  Future<StorageDetails> getAdminStorageDetails(int mediaId) async {
    final response = await _dio.get('/api/admin/storage/$mediaId');
    return StorageDetails.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Supprime partout le film, la série ou la saison [mediaId] : MediaHub le
  /// retire de sorraa ou de Radarr/Sonarr avec ses demandes, puis le serveur
  /// efface les fichiers. Irréversible : l'écran confirme avant d'appeler.
  ///
  /// [stopTracking] faux : le titre reste suivi par son gestionnaire, qui peut
  /// le retélécharger. À ne passer qu'à un serveur qui annonce
  /// [StorageList.trackingChoice].
  ///
  /// Le serveur attend MediaHub jusqu'à 80 s (sorraa efface avant de répondre,
  /// Sonarr relit toutes ses séries) : l'échéance de 30 s par défaut couperait
  /// avant lui. Elle passe par [ApiClient.receiveTimeoutKey] : l'intercepteur
  /// repose la sienne sur chaque appel, et les 90 s écrites dans `Options`
  /// n'ont jamais servi.
  Future<StorageDeleteReport> deleteAdminStorage(
    int mediaId, {
    bool stopTracking = true,
  }) async {
    final response = await _dio.delete(
      '/api/admin/storage/$mediaId',
      queryParameters: stopTracking ? null : const {'stop_tracking': false},
      options: Options(extra: const {
        ApiClient.receiveTimeoutKey: Duration(seconds: 90),
      }),
    );
    final report = Map<String, dynamic>.from(response.data as Map);
    // Un 200 qui n'est pas celui du serveur (page d'un proxy) n'est pas une
    // suppression réussie : illisible, il se dit incertain.
    if (report['files_removed'] is! num) throw TypeError();
    return StorageDeleteReport.fromJson(report);
  }
}
