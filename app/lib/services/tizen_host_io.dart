/// Implémentation hors navigateur de [TizenHost] — voir `tizen_host.dart`.
abstract final class TizenHost {
  static bool get hasAvPlay => false;

  static String? readDeviceName() => null;

  static void setVideoPlaneTransparent(bool transparent) {}

  static void exitApp() {}
}
