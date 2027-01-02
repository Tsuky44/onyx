import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';

/// Le compte choisi dans l'administration, commun aux onglets Comptes et
/// Appareils : on passe de la fiche d'un compte à ses appareils sans le
/// rechercher. Gardé le temps que la page des paramètres reste ouverte.
abstract final class AdminAccountChoice {
  static const _key = 'settings-admin-account';

  /// Nul : aucun compte choisi.
  static int? read(BuildContext context) =>
      PageStorage.maybeOf(context)?.readState(context, identifier: _key)
          as int?;

  static void write(BuildContext context, int? userId) =>
      PageStorage.maybeOf(context)
          ?.writeState(context, userId, identifier: _key);
}

/// Une ligne de la liste des comptes, à gauche d'une page d'administration en
/// deux volets : la choisie est éclairée.
class AdminAccountRow extends StatelessWidget {
  const AdminAccountRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final bool selected;

  /// Nul pour une ligne qu'on ne peut pas choisir, montrée en retrait.
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return Semantics(
      selected: selected,
      button: true,
      enabled: onTap != null,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: _row(trailing),
      ),
    );
  }

  Widget _row(Widget? trailing) => Material(
        color: selected
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppType.body,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.footnote,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 12),
                  trailing,
                ],
              ],
            ),
          ),
        ),
      );
}
