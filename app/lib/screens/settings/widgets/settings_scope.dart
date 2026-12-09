import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';

/// À qui un réglage s'applique : la question qu'on se pose avant de chercher
/// où il est (ADR-0100).
enum SettingsScope {
  /// Suit le compte sur tous ses appareils.
  account(Icons.person_outline_rounded),

  /// Reste sur cet appareil : son matériel, son réseau, son disque.
  device(Icons.devices_rounded),

  /// Vaut pour tous les comptes du serveur.
  server(Icons.dns_outlined);

  const SettingsScope(this.icon);

  final IconData icon;

  String get label => switch (this) {
        account => tr('Suit votre compte'),
        device => tr('Propre à cet appareil'),
        server => tr('Pour tout le serveur'),
      };
}

/// L'intertitre qui dit la portée des groupes qui le suivent. Utilisé là où une
/// même page mélange des portées (Lecture) ; une page d'une seule portée la
/// dit dans sa description.
class SettingsScopeHeading extends StatelessWidget {
  const SettingsScopeHeading(this.scope, {super.key});

  final SettingsScope scope;

  @override
  Widget build(BuildContext context) =>
      SettingsHeading(scope.label, icon: scope.icon);
}

/// Un intertitre en petites capitales au-dessus d'une colonne de cartes : ce
/// dont elles parlent (« Téléchargements »), ou à qui elles s'appliquent
/// ([SettingsScopeHeading]).
class SettingsHeading extends StatelessWidget {
  const SettingsHeading(this.label, {super.key, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 12),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: AppColors.textMuted),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: AppType.caption,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
