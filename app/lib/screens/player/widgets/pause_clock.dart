import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import 'onyx/onyx_chrome_theme.dart';

/// L'heure qu'il est, sur l'écran de pause : les heures en blanc, les minutes
/// en gris, en chiffres gras serrés, sur une ligne et sans deux-points. C'est
/// la couleur qui les sépare. Voir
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

  /// Ce que prend l'heure la plus large (« 00 00 ») en Manrope 800 : 2,70
  /// cadratins de chiffres, moins le resserrement, plus l'écart du milieu.
  static double widthFor(double size) => size * 2.6;

  /// Moins que le corps : des chiffres n'ont pas de jambage. Arrondi, parce
  /// que le moteur de texte arrondit la hauteur de ses lignes.
  static double heightFor(double size) => (size * 0.86).ceilToDouble();

  /// Le gris des minutes, blanc à 60 %. Plus sombre (46 % sur la maquette),
  /// il passait sous le contraste d'un grand texte (3) sur une image toute
  /// blanche, en haut de la fiche où le voile est le plus léger.
  static const Color minutesColor = OnyxChromeTheme.meta;

  /// Le blanc que la police laisse à gauche d'un chiffre : repris, pour que
  /// l'heure tombe d'aplomb avec le logo et le texte.
  static const double _bearing = 0.055;

  /// Les chiffres se touchent presque : une seule forme, pas quatre.
  static const double _tightening = 0.045;

  /// L'écart entre les heures et les minutes, en plus du resserrement que le
  /// dernier chiffre des heures porte à sa droite. Sans deux-points, il aide
  /// la couleur à les séparer.
  static const double _gap = 0.06;

  @override
  Widget build(BuildContext context) {
    final parts = time.split(':');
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
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _digits(parts.first, OnyxChromeTheme.title),
                if (parts.length > 1) ...[
                  SizedBox(width: size * _gap),
                  _digits(parts[1], minutesColor),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _digits(String digits, Color color) {
    return Text(
      digits,
      maxLines: 1,
      softWrap: false,
      style: TextStyle(
        color: color,
        fontSize: size,
        height: heightFor(size) / size,
        leadingDistribution: TextLeadingDistribution.even,
        // Le plus gras des Manrope embarqués (ADR-0025).
        fontWeight: FontWeight.w800,
        letterSpacing: -size * _tightening,
      ),
    );
  }
}
