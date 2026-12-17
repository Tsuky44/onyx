import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/onyx_menu.dart';
import '../library_filters.dart';

/// Les libellés du choix Animation, lus par `tr()` à l'affichage.
const Map<LibraryAnimationFilter, String> libraryAnimationOptions = {
  LibraryAnimationFilter.all: 'Tous les titres',
  LibraryAnimationFilter.only: 'Animation seulement',
  LibraryAnimationFilter.without: 'Sans animation',
};

/// Le choix Animation dans l'en-tête d'un catalogue, à côté de « Filtres » :
/// un geste suffit pour ne voir que l'animation, ou pour la retirer, sans
/// ouvrir le panneau ni ajouter d'onglet (ADR
/// 2026-12-15-tsuky-filtre-animation).
///
/// Le dessin du bouton « Filtres » : du texte secondaire sans cadre, en blanc
/// quand un choix est posé. Sur un téléphone, l'icône seule laisse la place
/// au titre.
class AnimationFilterButton extends StatelessWidget {
  const AnimationFilterButton({
    super.key,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final LibraryAnimationFilter value;
  final ValueChanged<LibraryAnimationFilter> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final active = value != LibraryAnimationFilter.all;
    final color = active ? AppColors.textPrimary : AppColors.textSecondary;
    final label =
        active ? tr(libraryAnimationOptions[value] ?? '') : tr('Animation');
    final button = OnyxMenuButton<LibraryAnimationFilter>(
      tooltip: tr('Animation'),
      onSelected: onChanged,
      items: [
        for (final entry in libraryAnimationOptions.entries)
          OnyxMenuItem<LibraryAnimationFilter>(
            value: entry.key,
            label: tr(entry.value),
            checked: entry.key == value,
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact) ...[
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: AppType.body,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Icon(AppIcons.animation, size: 18, color: color),
          ],
        ),
      ),
    );
    if (!compact) return button;
    // L'en-tête s'aligne sur la ligne de base du texte, que l'icône seule
    // n'a pas : son centre à hauteur des minuscules, comme le menu
    // d'affichage de la grille.
    return Baseline(
      baseline: 19,
      baselineType: TextBaseline.alphabetic,
      child: button,
    );
  }
}
