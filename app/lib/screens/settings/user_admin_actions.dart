import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../models/tonight_answer.dart';
import '../../providers/auth_provider.dart';
import '../../providers/tonight_provider.dart';
import '../../services/api_client.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../widgets/global/onyx_dialog.dart';
import 'widgets/admin/password_reset_dialog.dart';
import 'widgets/admin_prompts.dart';
import 'widgets/child_mode_dialog.dart';
import 'widgets/guardians_dialog.dart';
import 'widgets/permissions_sheet.dart';
import 'widgets/settings_ui.dart';
import 'widgets/user_account_tile.dart';

/// Ce qu'un administrateur fait d'un compte : changer ses droits, réinitialiser
/// son mot de passe ou son code, transférer la propriété, le supprimer.
///
/// Partagé par la liste des comptes d'un téléphone ou d'un téléviseur
/// ([UsersSection]) et par la fiche d'un compte sur un écran de bureau : les
/// mêmes confirmations, les mêmes messages, un seul endroit où les changer.
mixin UserAdminActions<T extends StatefulWidget> on State<T> {
  /// Relit la liste des comptes après une action qui la change.
  Future<void> reloadUsers();

  Future<void> editPermissions(User user) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      builder: (_) => PermissionsSheet(user: user),
    );
    if (saved == true) reloadUsers();
  }

  /// Fait d'un compte un profil enfant, change son âge ou lui rend ses droits.
  Future<void> editChildMode(User user) async {
    final maxAge = await pickChildAge(context, user);
    if (maxAge == null || maxAge == user.childMaxAge || !mounted) return;
    try {
      await context.read<ApiClient>().setChildMode(user.id, maxAge);
      if (!mounted) return;
      userAdminToast(maxAge == 0
          ? tr('{0} n’est plus un profil enfant.', [user.username])
          : tr('{0} est un profil enfant, jusqu’à {1} ans.',
              [user.username, maxAge]));
      reloadUsers();
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
  }

  /// Choisit les comptes qui ajoutent des titres à un profil enfant.
  Future<void> editGuardians(User child) async {
    final api = context.read<ApiClient>();
    final auth = context.read<AuthProvider>();
    try {
      final accounts = await api.getUsers();
      if (!mounted) return;
      final picked = await pickGuardians(
        context,
        // Relu avec les autres : un parent supprimé entre-temps serait
        // renvoyé tel quel, et le serveur refuserait toute la liste.
        child: accounts.firstWhere((account) => account.id == child.id,
            orElse: () => child),
        accounts: accounts,
      );
      if (picked == null || !mounted) return;
      await api.setGuardians(child.id, picked);
      userAdminToast(picked.isEmpty
          ? tr('{0} n’a plus de parent.', [child.username])
          : tr('Parents de {0} enregistrés.', [child.username]));
      // Le menu des fiches lit les enfants dans le profil en session : qui
      // vient de se choisir lui-même n'a pas à relancer l'app.
      await auth.refreshProfile();
      if (mounted) reloadUsers();
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
  }

  /// Coupe ou remet les idées pour ce soir d'un compte. Celles que la personne a
  /// coupées elle-même ne reviennent pas sans qu'on l'ait dit.
  Future<void> toggleTonight(User user) async {
    final enabled = user.tonightOff != null;
    final tonight = Provider.of<TonightProvider?>(context, listen: false);
    final isMe = context.read<AuthProvider>().currentUser?.id == user.id;
    if (user.tonightOff == TonightOff.self && !isMe) {
      final confirmed = await showOnyxConfirm(
        context,
        title: tr('Réactiver les idées pour ce soir de {0} ?', [user.username]),
        message: tr(
            '{0} les a désactivées dans son compte. Elles reviendront sur son '
            'accueil, et parfois en notification.',
            [user.username]),
        confirmLabel: tr('Réactiver'),
        icon: AppIcons.moon,
      );
      if (!confirmed || !mounted) return;
    }
    try {
      await context.read<ApiClient>().setUserTonight(user.id, enabled);
      // Son propre compte : l'accueil de cet appareil suit.
      if (isMe) tonight?.load();
      if (!mounted) return;
      userAdminToast(enabled
          ? tr('Idées pour ce soir réactivées pour {0}.', [user.username])
          : tr('Idées pour ce soir désactivées pour {0}.', [user.username]));
      reloadUsers();
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
  }

  /// Sur un serveur récent, la personne choisit elle-même son mot de passe ;
  /// sur un ancien, ou au choix, l'administrateur le tape.
  Future<void> resetPassword(User user) async {
    final api = context.read<ApiClient>();
    try {
      if (await api.supportsPasswordReset()) {
        if (!mounted) return;
        final choice =
            await showPasswordResetDialog(context, api: api, user: user);
        if (choice == PasswordResetChoice.linkCopied) {
          userAdminToast(tr('Lien copié.'));
        }
        if (choice != PasswordResetChoice.typeIt) return;
      }
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
      return;
    }
    if (mounted) await _typePassword(user);
  }

  Future<void> _typePassword(User user) async {
    final password = await promptNewPassword(
      context,
      title: tr('Réinitialiser le mot de passe de {0}', [user.username]),
      // Reset is a recovery, so it logs that account out everywhere.
      hint: tr('Les sessions ouvertes de ce compte seront fermées.'),
    );
    if (password == null || !mounted) return;
    try {
      await context.read<ApiClient>().resetUserPassword(user.id, password);
      if (!mounted) return;
      userAdminToast(tr('Mot de passe réinitialisé.'));
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
  }

  /// Retire le code d'un compte qui a perdu son téléphone et ses codes de
  /// secours (ADR-0041).
  Future<void> resetOtp(User user) async {
    final confirmed = await showOnyxConfirm(
      context,
      title: tr('Réinitialiser la validation en deux étapes de {0} ?',
          [user.username]),
      message: tr('Son mot de passe suffira à sa prochaine connexion. Si la '
          'politique du serveur l’impose, il devra alors configurer un '
          'nouveau code.'),
      confirmLabel: tr('Réinitialiser'),
      icon: AppIcons.reset,
    );
    if (!confirmed || !mounted) return;
    try {
      await context.read<ApiClient>().resetUserOtp(user.id);
      if (!mounted) return;
      userAdminToast(tr('Validation en deux étapes réinitialisée.'));
      reloadUsers();
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
  }

  Future<void> deleteUser(User user) async {
    final confirmed = await showOnyxConfirm(
      context,
      title: tr('Supprimer {0} ?', [user.username]),
      message: tr('Le compte et toutes ses données (progressions, sessions) '
          'seront supprimés définitivement.'),
      confirmLabel: tr('Supprimer'),
      destructive: true,
      icon: AppIcons.delete,
    );
    if (!confirmed || !mounted) return;
    try {
      await context.read<ApiClient>().deleteUser(user.id);
      reloadUsers();
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
  }

  Future<void> transferOwnership(User user) async {
    final confirmed = await showOnyxConfirm(
      context,
      title: tr('Transférer la propriété à {0} ?', [user.username]),
      message: tr('Vous ne serez plus propriétaire : ce compte pourra alors '
          'modifier vos droits, et vous ne pourrez plus modifier les '
          'siens.'),
      confirmLabel: tr('Transférer'),
      icon: AppIcons.switchUser,
    );
    if (!confirmed || !mounted) return;
    try {
      await context.read<ApiClient>().transferOwnership(user.id);
      if (!mounted) return;
      await context.read<AuthProvider>().refreshProfile();
      reloadUsers();
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
  }

  void userAdminToast(String message, {bool error = false}) {
    if (!mounted) return;
    showSettingsSnack(context, message, error: error);
  }

  void runUserAction(User user, UserAction action) => switch (action) {
        UserAction.permissions => editPermissions(user),
        UserAction.childMode => editChildMode(user),
        UserAction.guardians => editGuardians(user),
        UserAction.tonight => toggleTonight(user),
        UserAction.password => resetPassword(user),
        UserAction.otp => resetOtp(user),
        UserAction.transfer => transferOwnership(user),
        UserAction.delete => deleteUser(user),
      };
}
