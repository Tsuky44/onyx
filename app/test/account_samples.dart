import 'package:onyx/models/media_share.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/otp.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/services/api_client.dart';

/// Un compte et ses appareils, pour les tests de « Mon compte ».

const _minutesAgo = [
  0, 2, 40, 300, //
  1500, 2100, 2900, 4300, 5200, 7000, 9500,
  11000, 15000, 19000, 24000, 30000, 36000, 42000,
  44000, 52000, 60000, 75000, 90000, 110000, 125000,
];

const _clients = [
  'Windows 1.9.0', 'iOS 1.9.0', 'Web 1.9.0', 'tvOS 1.9.0', //
  'Android TV 1.8.2', 'macOS 1.8.0', 'Web 1.8.0', 'Android 1.8.1',
];

const _names = [
  'PC-SALON', 'iPhone', 'Chrome', 'Apple TV', //
  'SHIELD', 'MacBook', 'Firefox', 'Pixel 9',
];

/// [count] appareils, du plus récent au plus ancien ; le premier est celui
/// qu'on tient.
List<ConnectedDevice> sampleDevices(int count) => [
      for (var i = 0; i < count; i++)
        ConnectedDevice.fromJson({
          'id': i + 1,
          'user_id': 1,
          'username': 'mathis',
          'device_name': '${_names[i % _names.length]} ${i + 1}',
          'client': _clients[i % _clients.length],
          'last_seen_at': DateTime.now()
              .toUtc()
              .subtract(Duration(
                  minutes: _minutesAgo[i % _minutesAgo.length] +
                      7 * (i ~/ _minutesAgo.length)))
              .toIso8601String(),
          'address': i % 5 == 3 ? '82.64.1.$i' : '192.168.1.$i',
          'is_local': i % 5 != 3,
          'is_current': i == 0,
        }),
    ];

class AccountFakeApi extends ApiClient {
  AccountFakeApi({int devices = 25}) : devices = sampleDevices(devices);

  List<ConnectedDevice> devices;
  final revoked = <int>[];

  /// Les appareils que le serveur refuse de déconnecter.
  Set<int> refused = {};

  OtpStatus otp = const OtpStatus(
      policy: OtpPolicy.optional,
      enabled: false,
      required: false,
      recoveryCodesLeft: 0);

  @override
  String get baseUrl => 'http://maison.local';

  @override
  Future<List<ConnectedDevice>> getMyDevices() async => devices;

  @override
  Future<void> revokeMyDevice(int id) async {
    revoked.add(id);
    if (refused.contains(id)) throw Exception('refusé');
    devices = [
      for (final device in devices)
        if (device.id != id) device,
    ];
  }

  @override
  Future<OtpStatus> getOtpStatus() async => otp;

  @override
  Future<EmbyLinkStatus> getEmbyLink() async => EmbyLinkStatus(
      linked: true,
      url: 'https://emby.maison.local',
      username: 'mathis',
      lastSyncAt: DateTime(2027, 1, 2, 9, 30));

  @override
  Future<List<MediaShare>> listMediaShares() async => const [
        MediaShare(
            id: 1,
            mediaId: 4,
            title: 'Severance',
            subtitle: 'Saison 2',
            mediaType: 'season',
            status: 'active'),
      ];

  @override
  Future<PlaybackStats> getMyPlaybackStats(
          {int days = 30, bool allTime = false}) async =>
      throw Exception('hors ligne');
}

class AccountFakeAuth extends AuthProvider {
  AccountFakeAuth(super.api, this._permissions);

  final Permissions _permissions;

  @override
  User? get currentUser =>
      User(id: 1, username: 'mathis', permissions: _permissions);

  @override
  Permissions get permissions => _permissions;
}
