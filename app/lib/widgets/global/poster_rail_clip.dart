import 'package:material_ui/material_ui.dart';

import '../../tv/tv_mode.dart';

/// Le bord d'une rangée horizontale d'affiches : il coupe à gauche et à
/// droite, pas en haut ni en bas.
///
/// La liste découpait à son propre cadre, qui s'arrête au pied des affiches
/// (`PosterCard.railRoom` ne réserve rien dessous au bureau). L'affiche
/// pointée, qui grandit aussi un peu vers le bas (`PosterLift.anchor`),
/// perdait alors son pied, son liseré et son ombre : le cartouche du survol
/// paraissait tronqué sous le résumé. Réserver la place sous chaque rangée
/// aurait écarté toutes les rangées de l'écran pour un état passager ; on
/// laisse plutôt déborder verticalement, de [reach], ce que la rangée
/// suivante recouvre de toute façon.
///
/// Sur téléviseur, rien n'est découpé du tout (ADR-0118) : l'enfant est
/// rendu tel quel.
///
/// La liste enfant doit passer `clipBehavior: Clip.none`, sans quoi elle
/// découpe elle-même à son cadre avant ce bord.
class PosterRailClip extends StatelessWidget {
  final Widget child;

  const PosterRailClip({super.key, required this.child});

  /// Jusqu'où l'affiche soulevée peut peindre au-dessus et au-dessous de la
  /// rangée : son ombre au survol (12 px de décalage, 22 px de flou) et le
  /// peu que le zoom ajoute sous son pied.
  static const double reach = 40;

  @override
  Widget build(BuildContext context) {
    if (TvScope.of(context)) return child;
    return ClipRect(clipper: const _HorizontalClipper(), child: child);
  }
}

class _HorizontalClipper extends CustomClipper<Rect> {
  const _HorizontalClipper();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
      0, -PosterRailClip.reach, size.width, size.height + PosterRailClip.reach);

  @override
  bool shouldReclip(_HorizontalClipper oldClipper) => false;
}
