import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../models/tonight_answer.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../widgets/global/onyx_menu.dart';
import 'settings_ui.dart';
import 'user_rights.dart';

/// Ce qu'on peut faire d'un compte depuis la liste.
enum UserAction {
  permissions,
  childMode,
  guardians,
  tonight,
  password,
  otp,
  transfer,
  delete,
}

/// Une ligne de la liste des comptes : l'avatar carré, le nom, ses droits en
/// clair, une pastille de rôle et le menu de ses actions.
///
/// Les règles de droits vivent ici, au même endroit que le menu qu'elles
/// filtrent : seul le propriétaire touche au propriétaire, et personne ne se
/// supprime soi-même.
class UserAccountTile extends StatelessWidget {
  const UserAccountTile({
    super.key,
    required this.user,
    required this.isMe,
    required this.viewerIsOwner,
    required this.onAction,
  });

  final User user;
  final bool isMe;
  final bool viewerIsOwner;
  final ValueChanged<UserAction> onAction;

  /// Les actions que le spectateur a le droit d'engager sur ce compte, dans
  /// l'ordre du menu. Vide : le compte est celui du propriétaire et on ne l'est
  /// pas.
  static List<UserAction> actionsFor(
    User user, {
    required bool isMe,
    required bool viewerIsOwner,
  }) {
    final mayTouch = !user.isOwner || viewerIsOwner;
    return [
      // Un profil enfant n'a aucun droit à régler, et ne peut pas devenir
      // propriétaire ; un administrateur ne peut pas devenir un enfant.
      if (mayTouch && !user.isChild) UserAction.permissions,
      if (user.supportsChildMode &&
          !user.isOwner &&
          !user.permissions.manageUsers)
        UserAction.childMode,
      if (user.isChild && user.supportsGuardians) UserAction.guardians,
      if (mayTouch && user.supportsTonightChoice) UserAction.tonight,
      if (mayTouch) UserAction.password,
      if (user.otpEnabled && mayTouch) UserAction.otp,
      if (viewerIsOwner && !user.isOwner && !user.isChild) UserAction.transfer,
      if (!user.isOwner && !isMe) UserAction.delete,
    ];
  }

  /// Le nom d'une action, dans le menu comme dans la fiche d'un téléphone.
  static String labelOf(UserAction action, User user) => switch (action) {
        UserAction.permissions => tr('Modifier les droits'),
        UserAction.childMode => tr('Mode enfant…'),
        UserAction.guardians => tr('Parents…'),
        UserAction.tonight => user.tonightOff == null
            ? tr('Désactiver les idées pour ce soir')
            : tr('Réactiver les idées pour ce soir'),
        UserAction.password => tr('Réinitialiser le mot de passe'),
        UserAction.otp => tr('Réinitialiser la validation en deux étapes'),
        UserAction.transfer => tr('Transférer la propriété'),
        UserAction.delete => tr('Supprimer le compte'),
      };

  static IconData iconOf(UserAction action) => switch (action) {
        UserAction.permissions => AppIcons.settings,
        UserAction.childMode => AppIcons.person,
        UserAction.guardians => AppIcons.watchParty,
        UserAction.tonight => AppIcons.moon,
        UserAction.password => AppIcons.edit,
        UserAction.otp => AppIcons.reset,
        UserAction.transfer => AppIcons.switchUser,
        UserAction.delete => AppIcons.delete,
      };

  @override
  Widget build(BuildContext context) {
    final actions =
        actionsFor(user, isMe: isMe, viewerIsOwner: viewerIsOwner);
    return SettingsTile(
      leading: UserAvatar(user.username, size: 34, rounded: true),
      title: user.username,
      subtitle: [
        accountSummary(user),
        if (user.otpEnabled) tr('Validation en deux étapes'),
        if (user.tonightOff == TonightOff.self)
          tr('Idées du soir désactivées par ce compte')
        else if (user.tonightOff != null)
          tr('Idées du soir désactivées'),
      ].join(' · '),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (user.isOwner)
            SettingsPill(tr('Propriétaire'), color: AppColors.primary),
          if (isMe) ...[
            if (user.isOwner) const SizedBox(width: 6),
            SettingsPill(tr('Vous')),
          ],
          if (actions.isNotEmpty)
            OnyxMenuButton<UserAction>(
              tooltip: tr('Actions pour {0}', [user.username]),
              icon: AppIcons.moreVertical,
              items: [
                for (final action in actions)
                  OnyxMenuItem(
                    value: action,
                    label: labelOf(action, user),
                    icon: iconOf(action),
                    destructive: action == UserAction.delete,
                  ),
              ],
              onSelected: onAction,
            ),
        ],
      ),
    );
  }
}
