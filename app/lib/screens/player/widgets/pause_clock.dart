import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import 'onyx/onyx_chrome_theme.dart';

/// L'heure qu'il est, sur l'écran de pause, dans le lecteur et dans l'en-tête
/// de l'app : les heures en blanc, les deux-points et les minutes en gris, en
/// chiffres gras serrés, sur une ligne. Voir
/// `docs/adr/2026-12-01-fytroz-pause-l-heure-decoupee-dans-l-image.md`, et
/// `docs/adr/2026-12-17-tsuky-l-heure-dans-l-en-tete.md` pour les deux-points.
///
/// Tout son dessin est ici : on en change sans toucher au reste de l'écran,
/// qui ne connaît d'elle que l'heure, sa taille, et la place que cette taille
/// demande ([widthFor], [heightFor]).
///
/// Cette place est celle de l'**encre** des chiffres, pas celle de leurs
/// boîtes : le premier touche son bord gauche, le milieu de leur hauteur est le
/// sien. Les mesures de Manrope 800 sont vérifiées sur le fichier de la police
/// (`pause_clock_test.dart`).
class PauseClock extends StatelessWidget {
  const PauseClock({super.key, required this.time, required this.size});

  /// « 22:16 ».
  final String time;

  /// Le corps des chiffres, en points.
  final double size;

  /// Ce que prend l'heure la plus large, « 00:00 ». Toutes s'écrivent au même
  /// corps : mesuré sur l'heure affichée, il sauterait d'une minute à l'autre.
  static double widthFor(double size) => size * 2.737;

  /// Du haut au bas des chiffres ronds, qui dépassent les droits de chaque
  /// côté.
  static double heightFor(double size) => size * 0.75;

  /// Le gris des minutes, blanc à 60 %. Plus sombre (46 % sur la maquette),
  /// il passait sous le contraste d'un grand texte (3) sur une image toute
  /// blanche, au-dessus de la fiche où le voile est le plus léger.
  static const Color minutesColor = OnyxChromeTheme.meta;

  /// Le blanc que la police laisse à gauche de chaque chiffre, de 0 à 9.
  static const List<double> bearings = [
    0.07, 0.06, 0.05, 0.04, 0.05, 0.05, 0.07, 0.04, 0.06, 0.05,
  ];

  /// Les chiffres se touchent presque : une seule forme, pas quatre.
  static const double tightening = 0.045;

  /// Ce dont les deux-points remontent : la police les pose sur la hauteur
  /// des minuscules, sous le milieu des chiffres.
  static const double colonLift = 0.09;

  /// Ce dont le milieu des chiffres tombe sous le milieu de leur ligne : la
  /// police réserve plus de place aux accents qu'aux jambages.
  static const double drop = 0.023;

  /// La chasse de « 00:00 », resserrement compris : plus que son encre, des
  /// blancs du premier et du dernier chiffre.
  static const double advance = 2.828;

  /// Le blanc à gauche de l'heure, repris pour que son encre tombe d'aplomb
  /// avec le logo et le texte, quel que soit son premier chiffre. Le moteur
  /// partage l'interlettrage des deux côtés de chaque signe : la moitié du
  /// resserrement en a déjà repris une part (mesuré sur une capture, où
  /// l'heure débordait de la marge de ces quelques points).
  static double bearingFor(String time, double size) {
    final digit = time.isEmpty ? null : int.tryParse(time[0]);
    if (digit == null) return 0;
    return size * (bearings[digit] - tightening / 2);
  }

  @override
  Widget build(BuildContext context) {
    final parts = time.split(':');
    return Semantics(
      label: tr('Il est {0}', [time]),
      excludeSemantics: true,
      child: SizedBox(
        width: widthFor(size),
        height: heightFor(size),
        // Les boîtes des chiffres dépassent leur encre : elles sortent de la
        // place de l'heure, pas les chiffres.
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: 0,
          minHeight: 0,
          // Deux points de plus : le moteur de texte arrondit au-dessus la
          // largeur de chaque morceau, et « 00:00 » aurait rétréci d'un rien.
          maxWidth: size * advance + 2,
          maxHeight: double.infinity,
          // Une autre police (un téléviseur sans la nôtre) est plus large :
          // l'heure rapetisse plutôt que de passer sous le bloc voisin.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Transform.translate(
              offset: Offset(-bearingFor(time, size), -size * drop),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _digits(parts.first, OnyxChromeTheme.title),
                  if (parts.length > 1) ...[
                    Transform.translate(
                      offset: Offset(0, -size * colonLift),
                      child: _digits(':', minutesColor),
                    ),
                    _digits(parts[1], minutesColor),
                  ],
                ],
              ),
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
        height: 1,
        leadingDistribution: TextLeadingDistribution.even,
        // Le plus gras des Manrope embarqués (ADR-0025).
        fontWeight: FontWeight.w800,
        letterSpacing: -size * tightening,
      ),
    );
  }
}
