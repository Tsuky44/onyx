import 'cast_receiver.dart';

/// Sans Google Cast (le web) : aucun Chromecast.
abstract final class GoogleCastBackend {
  static Future<bool> ensureReady() async => false;

  static Stream<List<CastDevice>> devices() => const Stream.empty();

  static Future<void> stopDiscovery() async {}

  static Future<CastReceiver> connect(CastDevice device) =>
      Future.error(UnsupportedError('Google Cast indisponible ici'));

  static (CastReceiver, Map<String, Object?>?)? resume() => null;
}
