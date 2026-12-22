/// Implémentation hors navigateur de [TizenHost] — voir `tizen_host.dart`.
abstract final class TizenHost {
  static bool get hasAvPlay => false;

  static String? readDeviceName() => null;

  static void setVideoPlaneTransparent(bool transparent) {}

  static void exitApp() {}

  static bool get hasKeyboard => false;

  static void openKeyboard({
    required String value,
    required String type,
    required String label,
    required bool multiline,
    required void Function(String value, bool submitted) onClose,
  }) {}
}
