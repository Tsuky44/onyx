import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';

/// Les familles d'appareils de « Mon compte » : ce que dit l'application qui
/// s'annonce, une couleur et une icône par famille.
enum DeviceKind {
  computer(AppColors.deviceComputer, Icons.desktop_windows_rounded),
  phone(AppColors.devicePhone, Icons.smartphone_rounded),
  tv(AppColors.deviceTv, Icons.tv_rounded),
  browser(AppColors.deviceBrowser, Icons.language_rounded),

  /// Une session ouverte avant que l'app ne s'annonce.
  other(AppColors.statsRest, Icons.devices_other_rounded);

  const DeviceKind(this.color, this.icon);
  final Color color;
  final IconData icon;

  /// Dans l'ordre : « Android TV » est une télé, pas un téléphone, et webOS une
  /// télé, pas un navigateur.
  static DeviceKind of(String client) {
    final c = client.toLowerCase();
    bool has(String word) => c.contains(word);
    if (has('tv') || has('webos') || has('tizen')) return tv;
    if (has('android') || has('ios')) return phone;
    if (has('web')) return browser;
    if (has('macos') || has('windows') || has('linux')) return computer;
    return other;
  }

  String get plural => switch (this) {
        computer => tr('Ordinateurs'),
        phone => tr('Mobiles'),
        tv => tr('Télés'),
        browser => tr('Navigateurs'),
        other => tr('Autres'),
      };
}
