import 'package:material_ui/material_ui.dart';

import '../pause_clock.dart';
import 'onyx_chrome_clock.dart';
import 'onyx_chrome_theme.dart';

/// La rangée du haut d'un téléviseur et d'un écran à souris : le logo (et
/// Retour) à gauche, les boutons à droite, et l'heure au milieu exact de la
/// rangée, pas au milieu de ce qui reste entre les deux. Voir
/// `docs/adr/2026-12-16-tsuky-l-heure-au-centre-du-lecteur.md`.
///
/// Les boutons sont mesurés d'abord. L'heure ne se dessine que si elle tient
/// entre eux et le logo avec ses marges ; le logo reçoit alors la place
/// jusqu'à elle, et plus celle jusqu'aux boutons. Une fenêtre étroite la perd
/// plutôt que de la poser sur un bouton : une [Row] l'aurait poussée hors du
/// milieu, un [Stack] dessinée par-dessus.
class OnyxTopRow extends StatelessWidget {
  const OnyxTopRow({
    super.key,
    required this.metrics,
    required this.lead,
    required this.clockTicking,
    required this.leadMin,
    this.trail,
  });

  final OnyxChromeMetrics metrics;

  /// Retour et le logo. Reçoit une largeur fixe : un [Expanded] y est permis.
  final Widget lead;

  /// Le chrome est à l'image : l'heure bat (voir [OnyxChromeClock.ticking]).
  final bool clockTicking;

  /// Ce qu'il faut au moins laisser à gauche de l'heure : Retour, s'il y est,
  /// et assez de logo pour qu'on le reconnaisse ([logoMin]). En dessous, le
  /// logo l'emporte et l'heure ne se dessine pas.
  final double leadMin;

  final Widget? trail;

  /// La largeur sous laquelle un logo ne se reconnaît plus : quatre fois sa
  /// hauteur, celle des logos TMDB les plus allongés qu'on garde lisibles.
  static double logoMin(OnyxChromeMetrics m) => m.logoHeight * 4;

  /// La hauteur de la rangée : celle d'un bouton rond, ou du logo s'il est
  /// plus haut (un téléviseur).
  static double heightFor(OnyxChromeMetrics m) =>
      m.hitSize > m.logoHeight ? m.hitSize : m.logoHeight;

  @override
  Widget build(BuildContext context) {
    final size = OnyxChromeClock.sizeFor(metrics);
    return SizedBox(
      height: heightFor(metrics),
      child: CustomMultiChildLayout(
        delegate: OnyxTopRowLayout(
          // Plus que la place de l'heure, qui est celle de l'encre de ses
          // chiffres : la découpe posée à ce ras-là en mangeait le haut dès
          // que la ligne de base s'arrondissait au pixel. En hauteur, toute
          // leur ligne ; en largeur, de quoi loger leur lissage.
          clockSize: Size(PauseClock.widthFor(size) + 4, size),
          leadMin: leadMin,
        ),
        children: [
          LayoutId(id: OnyxTopRowLayout.lead, child: lead),
          // Une boîte nulle quand l'heure ne tient pas : rien ne doit
          // dépasser de sa boîte.
          LayoutId(
            id: OnyxTopRowLayout.clock,
            child: ClipRect(
              child: Center(
                child: OnyxChromeClock(metrics: metrics, ticking: clockTicking),
              ),
            ),
          ),
          if (trail case final trail?)
            LayoutId(id: OnyxTopRowLayout.trail, child: trail),
        ],
      ),
    );
  }
}

/// La mise en page d'[OnyxTopRow]. L'heure a une taille connue d'avance
/// ([clockSize]) : un délégué ne mesure chaque enfant qu'une fois, et il faut
/// savoir si elle tient avant de la poser.
class OnyxTopRowLayout extends MultiChildLayoutDelegate {
  OnyxTopRowLayout({required this.clockSize, required this.leadMin});

  final Size clockSize;

  /// Voir [OnyxTopRow.leadMin].
  final double leadMin;

  static const String lead = 'lead';
  static const String clock = 'clock';
  static const String trail = 'trail';

  /// L'écart minimal entre l'heure et ce qui l'entoure.
  static const double gap = 24;

  /// L'heure tient-elle au milieu d'une rangée de [width], devant des
  /// boutons larges de [trailWidth], en laissant [leadMin] à gauche ?
  static bool clockFits(
    double width,
    double trailWidth,
    Size clockSize, {
    required double leadMin,
  }) {
    final left = (width - clockSize.width) / 2;
    return left - gap >= leadMin &&
        left + clockSize.width + gap <= width - trailWidth;
  }

  @override
  void performLayout(Size size) {
    double centred(double h) => (size.height - h) / 2;

    var trailWidth = 0.0;
    if (hasChild(trail)) {
      final s = layoutChild(trail, BoxConstraints.loose(size));
      trailWidth = s.width;
      positionChild(trail, Offset(size.width - s.width, centred(s.height)));
    }

    var leadWidth = size.width - trailWidth - (trailWidth > 0 ? gap : 0);
    if (hasChild(clock)) {
      if (clockFits(size.width, trailWidth, clockSize, leadMin: leadMin)) {
        final left = (size.width - clockSize.width) / 2;
        layoutChild(clock, BoxConstraints.tight(clockSize));
        positionChild(clock, Offset(left, centred(clockSize.height)));
        leadWidth = left - gap;
      } else {
        layoutChild(clock, BoxConstraints.tight(Size.zero));
        positionChild(clock, Offset.zero);
      }
    }

    final width = leadWidth.clamp(0.0, size.width);
    final s = layoutChild(
      lead,
      BoxConstraints(minWidth: width, maxWidth: width, maxHeight: size.height),
    );
    positionChild(lead, Offset(0, centred(s.height)));
  }

  @override
  bool shouldRelayout(OnyxTopRowLayout oldDelegate) =>
      oldDelegate.clockSize != clockSize || oldDelegate.leadMin != leadMin;
}
