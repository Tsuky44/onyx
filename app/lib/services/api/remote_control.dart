part of '../api_client.dart';

/// Envoyer un média sur un autre appareil du compte, et le piloter. Voir
/// `server/handlers/remote_control.go`.
mixin _RemoteControlEndpoints {
  Dio get _dio;

  /// Ce que le serveur sait de la télécommande : rien (null), la boîte
  /// d'ordres (`remote_control`), ou aussi l'état publié (`remote_state`).
  Future<ServerCapabilities?> remoteCapabilities() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    if (info == null || !info.supports(ServerCapabilities.remoteControl)) {
      return null;
    }
    return info;
  }

  /// Attend les ordres postérieurs à [since], une vingtaine de secondes au
  /// plus. Tant que l'app attend ici, les autres appareils du compte la voient
  /// joignable. [shown] faux : l'appareil garde ce compte dans son carnet mais
  /// affiche une autre personne (capacité `remote_state`).
  Future<List<RemoteCommand>> pollRemoteInbox({
    required int since,
    bool shown = true,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get(
      '/api/me/remote/inbox',
      queryParameters: {'since': since, if (!shown) 'shown': 0},
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    return [
      for (final item in (data['commands'] as List? ?? const []))
        if (item is Map<String, dynamic>) RemoteCommand.fromJson(item),
    ];
  }

  /// [children] : aussi les appareils des enfants du compte, qui portent alors
  /// [RemoteDevice.child]. Un serveur plus ancien rend ceux du compte seul.
  Future<List<RemoteDevice>> listRemoteDevices({bool children = false}) async {
    final response = await _dio.get('/api/me/remote/devices',
        queryParameters: {if (children) 'children': 1});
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

  /// [mediaId] et [fromStart] ne servent qu'à [RemoteAction.play] ;
  /// [position] à `play` et `seek`. Une position nulle laisse l'appareil
  /// reprendre où en est le compte. [delta] sert à `seekBy`, [track] aux
  /// pistes, [prompt] et [accept] à `answer`. Le serveur efface ce que
  /// l'action n'utilise pas.
  Future<void> sendRemoteCommand(
    int deviceId, {
    required RemoteAction action,
    int mediaId = 0,
    Duration position = Duration.zero,
    bool fromStart = false,
    Duration delta = Duration.zero,
    String track = '',
    RemoteSettingKey? setting,
    RemotePrompt? prompt,
    bool accept = false,
  }) async {
    await _dio.post(
      '/api/me/remote/devices/$deviceId/commands',
      data: {
        'action': action.wire,
        'media_id': mediaId,
        'position_seconds': position.inSeconds,
        if (fromStart) 'from_start': true,
        if (delta != Duration.zero) 'delta_seconds': delta.inSeconds,
        if (track.isNotEmpty) 'track': track,
        if (setting != null) 'setting': setting.wire,
        if (prompt != null) 'prompt': prompt.wire,
        if (accept) 'accept': true,
      },
    );
  }

  /// Publie ce que le lecteur de cet appareil montre à ses télécommandes.
  Future<void> publishRemoteState(RemotePlayerState state) async {
    await _dio.put('/api/me/remote/state', data: state.toJson());
  }

  /// Attend l'état d'un appareil plus récent que [since], une vingtaine de
  /// secondes au plus. Sans [since], la réponse est immédiate.
  Future<RemoteStateUpdate> waitRemoteDeviceState(
    int deviceId, {
    int? since,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get(
      '/api/me/remote/devices/$deviceId/state',
      queryParameters: {if (since != null) 'since': since},
      cancelToken: cancelToken,
    );
    return RemoteStateUpdate.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }
}
