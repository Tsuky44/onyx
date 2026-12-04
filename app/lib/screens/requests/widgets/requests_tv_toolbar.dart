import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_icons.dart';
import '../../../tv/nav/tv_region.dart';
import 'request_type_switch.dart';

/// Ce qui restreint la grille du catalogue sur un téléviseur : le type à
/// gauche, les filtres avancés à droite.
///
/// Les capsules de filtres et le menu d'affichage des autres écrans n'y sont
/// pas : sur un téléviseur, les filtres restent une feuille
/// (`RequestFiltersSheet`). Le bouton qui l'ouvre est dans la barre : flottant
/// au-dessus de la grille, il n'était sur la ligne d'aucune affiche, et la
/// télécommande ne l'atteignait jamais.
///
/// La barre est une rangée pour la télécommande : on y entre par « Tout », et
/// non par le segment le plus proche de ce qu'on quitte.
class RequestsTvToolbar extends StatelessWidget {
  const RequestsTvToolbar({
    super.key,
    required this.type,
    required this.onTypeChanged,
    required this.onOpenFilters,
    required this.filtersActive,
    required this.onClearFilters,
  });

  final String type;
  final ValueChanged<String> onTypeChanged;
  final VoidCallback onOpenFilters;

  /// Un filtre avancé restreint la grille : la barre le dit, et sa puce les
  /// retire tous.
  final bool filtersActive;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    return TvRegion.rail(
      child: Row(
        children: [
          RequestTypeSwitch(selected: type, onChanged: onTypeChanged),
          const Spacer(),
          if (filtersActive) ...[
            Chip(
              label: Text(tr('Filtres avancés actifs')),
              deleteIcon: const Icon(AppIcons.close, size: 16),
              onDeleted: onClearFilters,
            ),
            const SizedBox(width: 12),
          ],
          TextButton.icon(
            onPressed: onOpenFilters,
            icon: const Icon(AppIcons.filters),
            label: Text(tr('Filtres avancés')),
          ),
        ],
      ),
    );
  }
}
