part of '../api_client.dart';

/// La cloche et les réglages de notifications gardés par le serveur (ADR
/// 2026-12-25-fytroz-notifications-par-groupes).
mixin _NotificationCenterEndpoints {
  Dio get _dio;
  Future<bool> _serverSupports(String capability);
  Future<T> _withAccount<T>(
      String accountId, Future<T> Function(Dio client) call);

  Future<bool> supportsNotificationCenter() =>
      _serverSupports(ServerCapabilities.notificationCenter);

  Future<bool> supportsNotificationKinds() =>
      _serverSupports(ServerCapabilities.notificationKinds);

  Future<bool> supportsLiveDownloads() =>
      _serverSupports(ServerCapabilities.liveDownloads);

  /// La cloche du compte. Avec [after], attend jusqu'à 25 secondes qu'elle
  /// change.
  Future<ServerBell> getServerBell({int? after, CancelToken? cancelToken}) async {
    final response = await _dio.get(
      '/api/me/notifications',
      queryParameters: {if (after != null) 'after': after},
      cancelToken: cancelToken,
    );
    return ServerBell.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  /// Sans [ids] : toutes.
  Future<void> markNoticesRead([List<int> ids = const []]) =>
      _dio.post<void>('/api/me/notifications/read', data: {'ids': ids});

  Future<NotificationSettings> getNotificationSettings() async =>
      _notificationSettings(await _dio.get('/api/me/notifications/settings'));

  Future<NotificationSettings> saveNotificationSettings(
          PersonalNotices personal) async =>
      _notificationSettings(await _dio.put('/api/me/notifications/settings',
          data: personal.toJson()));

  Future<NotificationSettings> setNotificationDevice(int id,
          {required bool enabled}) async =>
      _notificationSettings(await _dio.put(
          '/api/me/notifications/devices/$id',
          data: {'enabled': enabled}));

  /// Envoie l'exemple de [kind] à cet appareil, par le chemin des vraies.
  Future<void> sendNotificationSample(String kind) => _dio
      .post<void>('/api/me/notifications/sample', data: {'kind': kind});

  Future<NoticeGroups> getNoticeGroups() async =>
      _noticeGroups(await _dio.get('/api/notification-groups'));

  Future<NoticeGroups> createNoticeGroup(NoticeGroup group) async =>
      _noticeGroups(
          await _dio.post('/api/notification-groups', data: group.toJson()));

  Future<NoticeGroups> saveNoticeGroup(NoticeGroup group) async =>
      _noticeGroups(await _dio.put('/api/notification-groups/${group.id}',
          data: group.toJson()));

  Future<NoticeGroups> deleteNoticeGroup(int id) async =>
      _noticeGroups(await _dio.delete('/api/notification-groups/$id'));

  /// Confie au serveur de [accountId] l'adresse de la carte en direct de
  /// l'iPhone, qu'il fera avancer avec toutes les demandes du compte.
  Future<void> saveLiveActivity(String accountId, {required String endpoint}) =>
      _withAccount(
        accountId,
        (client) => client.put<void>('/api/me/push/live',
            data: {'thread': 'downloads', 'endpoint': endpoint}),
      );

  static NotificationSettings _notificationSettings(Response<dynamic> r) =>
      NotificationSettings.fromJson(Map<String, dynamic>.from(r.data as Map));

  static NoticeGroups _noticeGroups(Response<dynamic> r) =>
      NoticeGroups.fromJson(Map<String, dynamic>.from(r.data as Map));
}
