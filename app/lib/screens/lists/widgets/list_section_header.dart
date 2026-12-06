import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';

/// Ce qu'on peut faire d'une catégorie quand la liste se range : la monter, la
/// descendre, la renommer, la supprimer. Une action nulle ne se propose pas
/// (monter la première, renommer « Sans catégorie »).
@immutable
class ListSectionControls {
  const ListSectionControls({
    this.onMoveUp,
    this.onMoveDown,
    this.onRename,
    this.onDelete,
  });

  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;
}

/// L'en-tête d'une catégorie d'une liste : son nom, ce qu'elle contient et ce
/// que le compte en a vu. Un appui la replie ou la déplie ([onToggle]), sauf
/// sur un téléviseur, où un arrêt de plus par catégorie ralentirait la
/// télécommande.
///
/// Avec [controls], la liste se range : les commandes de la catégorie se
/// posent à droite du nom.
class ListSectionHeader extends StatelessWidget {
  const ListSectionHeader({
    super.key,
    required this.title,
    required this.total,
    required this.watched,
    this.collapsed = false,
    this.onToggle,
    this.controls,
    this.highlighted = false,
  });

  final String title;
  final int total;
  final int watched;
  final bool collapsed;
  final VoidCallback? onToggle;
  final ListSectionControls? controls;

  /// Un titre glissé survole l'en-tête : le lâcher le range ici.
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final counts = [
      trPlural(total, '{0} titre', '{0} titres'),
      if (watched > 0) trPlural(watched, '{0} vu', '{0} vus'),
    ].join(' · ');
    final name = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onToggle != null) ...[
          Icon(collapsed ? AppIcons.chevronRight : AppIcons.expand,
              size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.title3,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(counts,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.subhead)),
      ],
    );
    final toggle = onToggle;
    final controls = this.controls;
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.surfaceHover : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: toggle == null
                  ? Semantics(header: true, child: name)
                  : Semantics(
                      header: true,
                      button: true,
                      label: collapsed
                          ? tr('Déplier {0}', [title])
                          : tr('Replier {0}', [title]),
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: toggle,
                        borderRadius: BorderRadius.circular(12),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: name,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          if (controls != null) ...[
            if (controls.onMoveUp != null || controls.onMoveDown != null) ...[
              IconButton(
                tooltip: tr('Monter {0}', [title]),
                onPressed: controls.onMoveUp,
                icon: const Icon(AppIcons.moveUp, size: 18),
              ),
              IconButton(
                tooltip: tr('Descendre {0}', [title]),
                onPressed: controls.onMoveDown,
                icon: const Icon(AppIcons.moveDown, size: 18),
              ),
            ],
            if (controls.onRename != null)
              IconButton(
                tooltip: tr('Renommer {0}', [title]),
                onPressed: controls.onRename,
                icon: const Icon(AppIcons.edit, size: 18),
              ),
            if (controls.onDelete != null)
              IconButton(
                tooltip: tr('Supprimer {0}', [title]),
                onPressed: controls.onDelete,
                icon: const Icon(AppIcons.delete, size: 18),
              ),
          ],
        ],
      ),
    );
  }
}
