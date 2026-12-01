import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import 'onyx/onyx_chrome_theme.dart';

/// L'heure qu'il est, sur l'écran de pause : de grands chiffres fins, pleins,
/// d'un blanc à peine translucide. Voir
/// `docs/adr/2026-12-01-fytroz-pause-l-heure-decoupee-dans-l-image.md`.
///
/// Tout son dessin est ici : on en change sans toucher au reste de l'écran,
/// qui ne connaît d'elle que l'heure, sa taille, et la place que cette taille
/// demande ([widthFor], [heightFor]).
class PauseClock extends StatelessWidget {
  const PauseClock({super.key, required this.time, required this.size});

  /// « 22:16 ».
  final String time;

  /// Le corps des chiffres, en points.
  final double size;

  /// Ce que prend l'heure la plus large (« 06:09 ») en Manrope 300, resserrée.
  static double widthFor(double size) => size * 2.6;

  /// Moins que le corps : des chiffres n'ont pas de jambage. Arrondi, parce
  /// que le moteur de texte arrondit la hauteur de ses lignes.
  static double heightFor(double size) => (size * 0.86).ceilToDouble();

  /// Le blanc que la police laisse à gauche d'un chiffre : repris, pour que
  /// l'heure tombe d'aplomb avec le logo et le texte.
  static const double _bearing = 0.055;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tr('Il est {0}', [time]),
      excludeSemantics: true,
      child: SizedBox(
        width: widthFor(size),
        height: heightFor(size),
        // Une autre police (un téléviseur sans la nôtre) est plus large :
        // l'heure rapetisse plutôt que de passer sous le bloc voisin.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomLeft,
          child: Transform.translate(
            offset: Offset(-size * _bearing, 0),
            child: Text(
              time,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: OnyxChromeTheme.icon,
                fontSize: size,
                height: heightFor(size) / size,
                leadingDistribution: TextLeadingDistribution.even,
                // Le plus fin des Manrope embarqués (ADR-0025).
                fontWeight: FontWeight.w300,
                letterSpacing: -size * 0.04,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
