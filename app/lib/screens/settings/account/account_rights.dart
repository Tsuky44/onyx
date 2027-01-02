import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../providers/auth_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../widgets/settings_ui.dart';
import '../widgets/user_rights.dart';
import 'account_parts.dart';

/// Le nom court d'un droit, pour une pastille ; son nom entier reste dans
/// l'infobulle et pour un lecteur d'écran.
String _shortRight(String key) => switch (key) {
      'manage_settings' => tr('Paramètres'),
      'manage_library' => tr('Bibliothèque'),
      'manage_users' => tr('Utilisateurs'),
      'delete_media' => tr('Suppression'),
      'invite_users' => tr('Invitations'),
      'request_media' => tr('Demandes'),
      'share_media' => tr('Liens publics'),
      _ => key,
    };

/// Les droits du compte en une ligne.
String rightsSummary(AuthProvider auth) {
  final user = auth.currentUser;
  if (auth.isOwner) {
    return tr('Tous les droits sur {0}',
        [auth.activeServer?.displayName ?? tr('ce serveur')]);
  }
  return user != null && user.isChild
      ? accountSummary(user)
      : permissionsSummary(auth.permissions);
}

/// Ce que le compte a le droit de faire sur ce serveur : un membre sait à qui
/// demander, sans fouiller l'administration.
class AccountRightsCard extends StatelessWidget {
  const AccountRightsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final granted = [
      for (final (key, _) in permissionLabels)
        if (readPermission(auth.permissions, key)) key,
    ];
    return AccountCard(
      icon: Icons.verified_user_outlined,
      title: tr('Mes droits'),
      trailing: SettingsPill(granted.length == permissionLabels.length
          ? tr('Tous')
          : tr('{0} sur {1}', [granted.length, permissionLabels.length])),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (key, label) in permissionLabels)
                _RightChip(
                  short: _shortRight(key),
                  label: tr(label),
                  granted: granted.contains(key),
                ),
            ],
          ),
        ),
        // À qui demander ce qui manque ; un compte qui a tout n'a rien à
        // demander.
        if (granted.length < permissionLabels.length)
          AccountNote(tr('Un administrateur de {0} peut changer vos droits.',
              [auth.activeServer?.displayName ?? tr('ce serveur')])),
      ],
    );
  }
}

class _RightChip extends StatelessWidget {
  const _RightChip(
      {required this.short, required this.label, required this.granted});
  final String short;
  final String label;
  final bool granted;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          label: granted
              ? tr('{0} : autorisé', [label])
              : tr('{0} : non autorisé', [label]),
          excludeSemantics: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  granted ? Icons.check_rounded : Icons.remove_rounded,
                  size: 14,
                  color: granted ? AppColors.success : AppColors.textMuted,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    short,
                    style: TextStyle(
                      color: granted
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                      fontSize: AppType.footnote,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Les mêmes droits en toutes lettres, pour la page qu'ouvre un téléviseur.
class AccountRightsGroup extends StatelessWidget {
  const AccountRightsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final server = auth.activeServer?.displayName ?? tr('ce serveur');
    return SettingsGroup(
      icon: Icons.verified_user_outlined,
      title: tr('Mes droits'),
      subtitle: rightsSummary(auth),
      footer: auth.isOwner
          ? tr('Vous avez créé {0} : ces droits ne se retirent pas.', [server])
          : tr('Un administrateur de {0} peut changer vos droits.', [server]),
      children: [
        for (final (key, label) in permissionLabels)
          SettingsTile(
            icon: readPermission(auth.permissions, key)
                ? Icons.check_rounded
                : Icons.remove_rounded,
            iconColor: readPermission(auth.permissions, key)
                ? AppColors.success
                : AppColors.textMuted,
            title: tr(label),
            showChevron: false,
            // Une ligne qu'on ne peut pas viser ne se lirait pas jusqu'en bas
            // à la télécommande.
            onTap: () {},
          ),
      ],
    );
  }
}
