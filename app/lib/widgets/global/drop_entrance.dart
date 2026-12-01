import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/app_motion.dart';
import 'season_liquid.dart';

/// Fait entrer [child] depuis le bord droit de l'écran comme une goutte, et
/// l'y renvoie quand [shown] repasse à faux.
///
/// La goutte de la rangée des saisons (ADR-0092) donne le geste : elle part
/// en s'étirant dans le sens de sa course, dépasse sa place, revient en
/// rebondissant et se pose ronde. Ici le même ressort ([SeasonSpring.grow])
/// porte l'arrivée, et l'étirement suit la vitesse du moment : le bouton est
/// allongé en plein élan, tassé quand il rebondit, rond au repos. Le départ
/// est plus sec, sans rebond : il ne faut pas retenir l'œil sur ce qui s'en
/// va.
///
/// Tout passe par la peinture ([Transform]) : rien ne se remet en page
/// pendant l'animation. Sous « réduire les animations » et en mode léger, le
/// bouton apparaît et disparaît en fondu, sans bouger. Caché, il ne se
/// touche pas et ne se lit pas aux lecteurs d'écran.
class DropEntrance extends StatefulWidget {
  const DropEntrance({
    super.key,
    required this.shown,
    required this.child,
    this.travel = 96,
  });

  final bool shown;
  final Widget child;

  /// La distance parcourue depuis l'extérieur, en pixels : assez pour que
  /// [child] parte tout entier hors de l'écran depuis sa place.
  final double travel;

  /// La durée de l'arrivée, celle d'un trajet de goutte entre deux saisons :
  /// le ressort a besoin de ce temps pour dépasser et revenir.
  static const Duration enter = Duration(milliseconds: 700);

  /// Le départ, plus court : sans rebond, il se lit dans la plage des
  /// mouvements ordinaires de l'app.
  static const Duration exit = AppMotion.emphasis;

  /// Le ressort de l'arrivée, celui d'une bulle de saison qui se gonfle.
  static const Curve enterCurve = SeasonSpring.grow(span: 0.7);

  /// Étirement maximal dans le sens de la course, en plein élan.
  static const double maxStretch = 0.28;

  @override
  State<DropEntrance> createState() => _DropEntranceState();
}

class _DropEntranceState extends State<DropEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.shown ? 1 : 0,
    duration: DropEntrance.enter,
    reverseDuration: DropEntrance.exit,
  );

  @override
  void didUpdateWidget(DropEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown == oldWidget.shown) return;
    if (widget.shown) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// La place du bouton à l'instant [t] : 0 dehors, 1 à sa place, un peu
  /// plus de 1 quand il dépasse en arrivant.
  double _place(double t, {required bool entering}) => entering
      ? DropEntrance.enterCurve.transform(t)
      : Curves.easeInCubic.transform(t);

  @override
  Widget build(BuildContext context) {
    final reduced = AppMotion.reduced(context);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value;
        final hidden = t == 0 && !widget.shown;
        Widget result;
        if (reduced) {
          result = Opacity(opacity: Curves.easeOut.transform(t), child: child);
        } else {
          // L'arrivée se lit sur le ressort, le départ sur sa courbe sèche,
          // même si le geste change de sens en route.
          final entering = _controller.status == AnimationStatus.forward ||
              _controller.status == AnimationStatus.completed;
          final place = _place(t, entering: entering);
          // La vitesse, estimée sur un pas de l'horloge : elle étire la goutte
          // en plein élan et la tasse quand elle rebondit.
          const step = 1 / 120;
          final ahead = _place(math.min(1, t + step), entering: entering);
          final speed = ((ahead - place) / step).abs();
          final stretch = DropEntrance.maxStretch * (speed / 3).clamp(0.0, 1.0);
          result = Transform.translate(
            offset: Offset((1 - place) * widget.travel, 0),
            child: Transform.scale(
              scaleX: 1 + stretch,
              scaleY: 1 - stretch * 0.6,
              child: child,
            ),
          );
        }
        return IgnorePointer(
          ignoring: !widget.shown,
          child: ExcludeSemantics(
            excluding: !widget.shown,
            // Dehors, il ne se peint plus du tout.
            child: Offstage(offstage: hidden, child: result),
          ),
        );
      },
    );
  }
}
