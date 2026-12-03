part of '../api_client.dart';

/// Envoyer un média sur un autre appareil du compte, et le piloter. Voir
/// `server/handlers/remote_control.go`.
mixin _RemoteControlEndpoints {
  Dio get _dio;

  /// Le serveur connaît les routes de la télécommande.
  Future<bool> supportsRemoteControl() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.remoteControl);
  }

  /// Attend les ordres postérieurs à [since], une vingtaine de secondes au
  /// plus. Tant que l'app attend ici, les autres appareils du compte la voient
  /// joignable.
  Future<List<RemoteCommand>> pollRemoteInbox({
    required int since,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get(
      '/api/me/remote/inbox',
      queryParameters: {'since': since},
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    return [
      for (final item in (data['commands'] as List? ?? const []))
        if (item is Map<String, dynamic>) RemoteCommand.fromJson(item),
    ];
  }

  Future<List<RemoteDevice>> listRemoteDevices() async {
    final response = await _dio.get('/api/me/remote/devices');
    final data = Map<String, dynamic>.from(response.data as Map);
    return [
      for (final item in (data['devices'] as List? ?? const []))
        if (item is Map<String, dynamic>) RemoteDevice.fromJson(item),
    ];
  }

  Future<RemoteDevice> getRemoteDevice(int id) async {
    final response = await _dio.get('/api/me/remote/devices/$id');
    return RemoteDevice.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// [mediaId] ne sert qu'à [RemoteAction.play] ; [position] à `play` et
  /// `seek`. Une position nulle laisse l'appareil reprendre où en est le compte.
  Future<void> sendRemoteCommand(
    int deviceId, {
    required RemoteAction action,
    int mediaId = 0,
    Duration position = Duration.zero,
  }) async {
    await _dio.post(
      '/api/me/remote/devices/$deviceId/commands',
      data: {
        'action': action.name,
        'media_id': mediaId,
        'position_seconds': position.inSeconds,
      },
    );
  }
}
