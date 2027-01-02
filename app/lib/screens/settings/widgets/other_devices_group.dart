import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/app_platform.dart';
import '../../../utils/store_build.dart';
import '../pages/apps_page.dart';
import '../tv_link_scanner_screen.dart';
import 'settings_ui.dart';

/// Brancher un autre écran sur ce compte, ou y installer Onyx.
///
/// « Ajouter », dans la carte « Mes appareils » de « Mon compte », y mène : tout
/// ce qui touche aux appareils d'un compte se règle au même endroit.
abstract final class AddDevice {
  // Le lien se fait en scannant le code affiché par l'autre écran
  // (téléviseur, navigateur, ordinateur) : il faut une caméra, donc un
  // téléphone.
  static bool _canLink(BuildContext context) =>
      AppPlatform.isMobile && !TvScope.of(context);

  // Une Apple TV n'ouvre pas de lien et ne choisit pas de fichier : ni
  // installer ailleurs, ni publier un installeur n'y a de sens. Un build
  // store ne propose pas d'installeurs non plus (ADR-0046).
  static bool get _canInstall => !AppPlatform.isTvOS && !StoreBuild.enabled;

  static bool isPossible(BuildContext context) =>
      _canLink(context) || _canInstall;

  /// Une seule façon de faire s'ouvre tout de suite ; deux se choisissent.
  static Future<void> open(BuildContext context) {
    final canLink = _canLink(context);
    if (canLink && _canInstall) {
      return pushSettingsSubpage(
        context,
        title: tr('Ajouter un appareil'),
        builder: (_) => ListView(
          padding: const EdgeInsets.all(20),
          children: const [_AddDeviceGroup()],
        ),
      );
    }
    return canLink ? _link(context) : _install(context);
  }

  static Future<void> _link(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const TvLinkScannerScreen()),
      );

  static Future<void> _install(BuildContext context) => pushSettingsSubpage(
        context,
        title: tr('Applications'),
        builder: (_) => const AppsPage(),
      );
}

class _AddDeviceGroup extends StatelessWidget {
  const _AddDeviceGroup();

  @override
  Widget build(BuildContext context) => SettingsGroup(
        icon: Icons.add_to_queue_rounded,
        title: tr('Ajouter un appareil'),
        children: [
          SettingsTile(
            icon: Icons.qr_code_scanner_rounded,
            iconColor: AppColors.primary,
            title: tr('Connecter un appareil'),
            subtitle: tr('Scannez le code QR affiché par Onyx sur un '
                'téléviseur, un ordinateur ou un navigateur : il se '
                'connecte à votre compte, sans mot de passe.'),
            onTap: () => AddDevice._link(context),
          ),
          SettingsTile(
            icon: Icons.download_for_offline_rounded,
            title: tr('Installer Onyx sur un autre appareil'),
            subtitle: tr('Les installeurs servis par votre serveur.'),
            onTap: () => AddDevice._install(context),
          ),
        ],
      );
}
