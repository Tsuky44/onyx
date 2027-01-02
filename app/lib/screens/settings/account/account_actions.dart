import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/media_share.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../utils/password_policy.dart';
import '../../../widgets/global/onyx_dialog.dart';
import '../pages/emby_sync_page.dart';
import '../pages/shares_page.dart';
import '../user_admin_sections.dart' show promptPassword;
import '../widgets/otp_security_group.dart';
import '../widgets/settings_ui.dart';
import 'account_controller.dart';
import 'account_rights.dart';

/// Ce que font les lignes de « Mon compte », pour les cartes comme pour le menu
/// d'un téléviseur.

Future<void> changeOwnPassword(BuildContext context) async {
  final current = await promptPassword(
    context,
    title: tr('Mot de passe actuel'),
    label: tr('Mot de passe actuel'),
  );
  if (current == null || !context.mounted) return;
  final next = await promptPassword(
    context,
    title: tr('Nouveau mot de passe'),
    minLength: minNewPasswordLength,
  );
  if (next == null || !context.mounted) return;
  try {
    await context.read<ApiClient>().changeOwnPassword(current, next);
    if (context.mounted) {
      showSettingsSnack(context, tr('Mot de passe mis à jour.'));
    }
  } catch (_) {
    if (context.mounted) {
      showSettingsSnack(context, tr('Mot de passe actuel incorrect.'),
          error: true);
    }
  }
}

/// L'activation tient dans un dialogue ; les codes de secours et la
/// désactivation ont leur page.
Future<void> activateOtp(
    BuildContext context, AccountController controller) async {
  if (await enableOwnOtp(context)) await controller.loadOtp();
}

Future<void> manageOtp(
    BuildContext context, AccountController controller) async {
  await pushSettingsSubpage(
    context,
    title: tr('Validation en deux étapes'),
    builder: (_) => ListView(
      padding: const EdgeInsets.all(20),
      children: const [OtpSecurityGroup()],
    ),
  );
  await controller.loadOtp();
}

Future<void> syncEmby(
    BuildContext context, AccountController controller) async {
  try {
    final result = await controller.syncEmby();
    if (!context.mounted) return;
    showSettingsSnack(
        context,
        result.pulled == 0 && result.pushed == 0
            ? tr('Déjà à jour.')
            : tr('{0} reçue(s) d’Emby, {1} envoyée(s) à Emby.',
                [result.pulled, result.pushed]));
  } catch (e) {
    if (context.mounted) {
      showSettingsSnack(
          context, settingsErrorText(e, tr('Échec de la synchronisation.')),
          error: true);
    }
  }
}

Future<void> manageEmby(
    BuildContext context, AccountController controller) async {
  await pushSettingsSubpage(context,
      title: tr('Synchro Emby'), builder: (_) => const EmbySyncPage());
  await controller.loadEmby();
}

Future<void> manageShares(
    BuildContext context, AccountController controller) async {
  await pushSettingsSubpage(context,
      title: tr('Liens de partage'), builder: (_) => const SharesPage());
  await controller.loadShares();
}

Future<void> cutShare(BuildContext context, AccountController controller,
    MediaShare share) async {
  final confirmed = await confirmSettingsAction(
    context,
    title: tr('Couper ce lien ?'),
    message: tr(
        'Le lien vers « {0} » ne s’ouvrira plus, et une lecture en '
        'cours s’arrêtera tout de suite.',
        [share.title]),
    confirmLabel: tr('Couper'),
  );
  if (!confirmed || !context.mounted) return;
  try {
    await controller.cutShare(share);
    if (context.mounted) showSettingsSnack(context, tr('Lien coupé.'));
  } catch (e) {
    if (context.mounted) {
      showSettingsSnack(
          context, settingsErrorText(e, tr('Échec de la suppression.')),
          error: true);
    }
  }
}

Future<void> showRights(BuildContext context) => pushSettingsSubpage(
      context,
      title: tr('Mes droits'),
      builder: (_) => ListView(
        padding: const EdgeInsets.all(20),
        children: const [AccountRightsGroup()],
      ),
    );

Future<void> signOut(BuildContext context) async {
  final auth = context.read<AuthProvider>();
  final navigator = Navigator.of(context);
  if (!await confirmSignOut(context) || !context.mounted) return;
  navigator.popUntil((route) => route.isFirst);
  await auth.logout();
}

Future<void> deleteOwnAccount(BuildContext context) async {
  final confirmed = await confirmSettingsAction(
    context,
    title: tr('Supprimer votre compte ?'),
    message: tr('Votre compte, votre progression, vos réglages et vos sessions '
        'sont effacés de ce serveur, définitivement. Les fichiers de '
        'la médiathèque ne sont pas touchés.'),
    confirmLabel: tr('Continuer'),
  );
  if (!confirmed || !context.mounted) return;
  final password = await promptPassword(
    context,
    title: tr('Confirmez avec votre mot de passe'),
    label: tr('Mot de passe'),
  );
  if (password == null || !context.mounted) return;
  final auth = context.read<AuthProvider>();
  final navigator = Navigator.of(context);
  try {
    await context.read<ApiClient>().deleteOwnAccount(password);
  } catch (e) {
    if (context.mounted) {
      showSettingsSnack(context,
          settingsErrorText(e, tr('Impossible de supprimer le compte.')),
          error: true);
    }
    return;
  }
  navigator.popUntil((route) => route.isFirst);
  await auth.logout();
}
