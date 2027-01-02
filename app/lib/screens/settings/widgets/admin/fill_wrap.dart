import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Des cartes de même largeur sur autant de colonnes qu'il en tient ; la
/// dernière rangée, incomplète, s'étire sur toute la largeur.
///
/// Un `Wrap` plutôt que des rangées : une carte qui change de place parce
/// qu'une autre est partie garde son état, et ne rejoue pas son arrivée.
class FillWrap extends StatelessWidget {
  const FillWrap({
    super.key,
    required this.children,
    required this.columnsFor,
    this.gap = 12,
  });

  final List<Widget> children;

  /// Le nombre de colonnes pour une largeur donnée.
  final int Function(double width) columnsFor;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final count = children.length;
      final columns = math.max(1, math.min(columnsFor(width), count));
      final rest = count % columns;
      double share(int parts) => (width - gap * (parts - 1)) / parts;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (i, child) in children.indexed)
            SizedBox(
              key: child.key,
              // Un centième de moins : la somme arrondie ne doit pas dépasser
              // la largeur, sans quoi la dernière carte passe à la ligne.
              width: share(rest > 0 && i >= count - rest ? rest : columns) -
                  0.01,
              child: child,
            ),
        ],
      );
    });
  }
}
