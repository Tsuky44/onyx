/// Qui a Onyx ouvert en ce moment, et le journal des connexions. Miroir de
/// `server/handlers/presence.go` (ADR
/// 2027-01-02-fytroz-qui-est-connecte-en-ce-moment).
library;

import '../l10n/tr.dart';

int _int(Object? raw) => (raw as num?)?.toInt() ?? 0;
String _str(Object? raw) => raw as String? ?? '';
DateTime _date(Object? raw) =>
    DateTime.tryParse(_str(raw))?.toLocal() ??
    DateTime.fromMillisecondsSinceEpoch(0);

String _deviceLabel(String device, String client) => device.isNotEmpty
    ? device
    : client.isNotEmpty
        ? client
        : tr('Appareil sans nom');

/// Une app ouverte sur un appareil.
class OnlineApp {
  /// Celui de `NowPlayingSession.sessionId` : ce que cet appareil lit.
  final String sessionId;
  final int userId;
  final String username;

  /// L'image de profil du compte, à lire par `ProfileAvatar.parse`.
  final String avatar;
  final String deviceName;
  final String client;
  final bool isLocal;

  /// L'appareil qui regarde cet écran.
  final bool isCurrent;

  /// Depuis combien de temps l'app était ouverte quand le serveur a répondu.
  final Duration open;

  const OnlineApp({
    required this.sessionId,
    required this.userId,
    required this.username,
    required this.avatar,
    required this.deviceName,
    required this.client,
    required this.isLocal,
    required this.isCurrent,
    required this.open,
  });

  String get deviceLabel => _deviceLabel(deviceName, client);

  factory OnlineApp.fromJson(Map<String, dynamic> json) => OnlineApp(
        sessionId: _str(json['session_id']),
        userId: _int(json['user_id']),
        username: _str(json['username']),
        avatar: _str(json['avatar']),
        deviceName: _str(json['device_name']),
        client: _str(json['client']),
        isLocal: json['is_local'] as bool? ?? false,
        isCurrent: json['is_current'] as bool? ?? false,
        open: Duration(milliseconds: _int(json['open_ms'])),
      );
}

/// Une connexion, passée ou en cours.
class AppVisit {
  final int id;
  final int userId;
  final String username;
  final String avatar;
  final String deviceName;
  final String client;
  final bool isLocal;

  /// L'appareil venait de se connecter à ce compte.
  final bool newSession;
  final DateTime startedAt;
  final DateTime lastSeenAt;
  final bool online;

  const AppVisit({
    required this.id,
    required this.userId,
    required this.username,
    required this.avatar,
    required this.deviceName,
    required this.client,
    required this.isLocal,
    required this.newSession,
    required this.startedAt,
    required this.lastSeenAt,
    required this.online,
  });

  String get deviceLabel => _deviceLabel(deviceName, client);

  /// Deux heures du serveur : la durée ne dépend pas de l'horloge d'ici.
  Duration get length => lastSeenAt.difference(startedAt);

  factory AppVisit.fromJson(Map<String, dynamic> json) => AppVisit(
        id: _int(json['id']),
        userId: _int(json['user_id']),
        username: _str(json['username']),
        avatar: _str(json['avatar']),
        deviceName: _str(json['device_name']),
        client: _str(json['client']),
        isLocal: json['is_local'] as bool? ?? false,
        newSession: json['new_session'] as bool? ?? false,
        startedAt: _date(json['started_at']),
        lastSeenAt: _date(json['last_seen_at']),
        online: json['online'] as bool? ?? false,
      );
}
