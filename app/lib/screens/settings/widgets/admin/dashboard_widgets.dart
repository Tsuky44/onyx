import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';
import '../settings_ui.dart';

/// Les pièces de la vue d'ensemble d'Activité : une ligne « clé : valeur » de
/// la carte du serveur et une ligne « à traiter ».

/// Une ligne de la carte du serveur : ce qu'on mesure à gauche, sa valeur à
/// droite.
class AdminInfoRow extends StatelessWidget {
  const AdminInfoRow(this.label, this.value, {super.key, this.trailing});

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.subhead),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppType.subhead),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// Une chose qui attend une décision, avec son nombre : « 2 — Demandes
/// d'accès ». Le nombre est blanc quand il faut agir, orange quand c'est à
/// vérifier.
class AdminTodoTile extends StatelessWidget {
  const AdminTodoTile({
    super.key,
    required this.count,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.warning = false,
  });

  final int count;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final fill = warning
        ? AppColors.warning.withValues(alpha: 0.16)
        : AppColors.textPrimary;
    final ink = warning ? AppColors.warning : AppColors.background;
    return SettingsTile(
      leading: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          '$count',
          style: TextStyle(
            color: ink,
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
  }
}
