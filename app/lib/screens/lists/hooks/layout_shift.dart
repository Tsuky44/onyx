import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../theme/app_motion.dart';

/// Fait glisser à leur nouvelle place les morceaux d'une page qui se
/// réarrange : une affiche qu'on vient de lâcher, celles qui lui font de la
/// place, une catégorie qui monte d'un cran.
///
/// Chaque [ShiftedBox] retient où il était dans la page. Quand la mise en page
/// le pose ailleurs, il se peint d'abord à l'ancienne place puis rejoint la
/// nouvelle : l'œil suit le titre au lieu de le chercher. La place se retient
/// par [ShiftedBox.id] et non par widget, parce qu'une affiche qui change de
/// catégorie change de grille : c'est un autre widget qui la peint.
class LayoutShift {
  LayoutShift(this._scroll);

  /// La page qui défile. Les places se retiennent dans son repère, défilement
  /// déduit : ni défiler, ni la transition qui amène ou emporte la page ne
  /// déplacent quoi que ce soit.
  final ScrollController _scroll;

  /// Faux sous « réduire les animations » : tout se pose d'un coup.
  bool enabled = true;

  final Map<Object, Offset> _places = {};
  final Map<Object, _RenderShiftedBox> _live = {};
  final Set<Object> _gone = {};

  RenderBox? get _frame {
    if (_scroll.positions.length != 1) return null;
    final frame =
        _scroll.position.context.notificationContext?.findRenderObject();
    return frame is RenderBox && frame.attached ? frame : null;
  }

  /// La place de [box] dans la page, ou null tant qu'elle n'en a pas (une
  /// affiche gardée en vie hors de l'écran n'est posée nulle part).
  Offset? _placeOf(RenderBox box) {
    final frame = _frame;
    if (frame == null) return null;
    final inFrame = box.localToGlobal(Offset.zero, ancestor: frame);
    if (!inFrame.isFinite) return null;
    return inFrame.translate(0, _scroll.offset);
  }

  /// Fait partir [id] de [onScreen] à sa prochaine mise en page : l'affiche
  /// qu'on lâche rejoint sa place depuis le pointeur, pas depuis celle
  /// qu'elle a quittée.
  void startFrom(Object id, Offset onScreen) {
    final frame = _frame;
    if (frame == null) return;
    _places[id] = frame.globalToLocal(onScreen).translate(0, _scroll.offset);
    // Lâchée là où elle était, l'affiche ne change pas de place et rien ne la
    // repeindrait : elle y revient quand même depuis le pointeur.
    _live[id]?.markNeedsPaint();
  }

  void _attach(Object id, _RenderShiftedBox box) {
    _live[id] = box;
    _gone.remove(id);
  }

  void _detach(Object id, _RenderShiftedBox box) {
    if (!identical(_live[id], box)) return;
    _live.remove(id);
    // Une affiche qui change de grille est détachée puis rattachée dans la
    // même image : on n'oublie sa place qu'après, si personne ne l'a reprise.
    // Celle qui sort de l'écran, elle, s'oublie : revenue plus tard, elle ne
    // doit pas arriver en glissant d'une place d'un autre temps.
    if (_gone.isEmpty) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        for (final id in _gone) {
          if (!_live.containsKey(id)) _places.remove(id);
        }
        _gone.clear();
      });
    }
    _gone.add(id);
  }
}

/// Un morceau de page qui glisse à sa nouvelle place quand la mise en page le
/// déplace. Voir [LayoutShift].
class ShiftedBox extends StatefulWidget {
  const ShiftedBox({
    super.key,
    required this.id,
    required this.shift,
    required this.child,
  });

  /// Ce qui reste le même d'une mise en page à l'autre : le titre, la
  /// catégorie.
  final Object id;
  final LayoutShift shift;
  final Widget child;

  /// Ce qui reste à parcourir au morceau que [box] peint, nul quand il est
  /// posé.
  @visibleForTesting
  static Offset remainingOf(RenderObject box) =>
      (box as _RenderShiftedBox)._remaining;

  @override
  State<ShiftedBox> createState() => _ShiftedBoxState();
}

class _ShiftedBoxState extends State<ShiftedBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: AppMotion.emphasis);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.shift.enabled = !AppMotion.reduced(context);
    return _ShiftedRender(
      id: widget.id,
      shift: widget.shift,
      controller: _controller,
      child: widget.child,
    );
  }
}

class _ShiftedRender extends SingleChildRenderObjectWidget {
  const _ShiftedRender({
    required this.id,
    required this.shift,
    required this.controller,
    required super.child,
  });

  final Object id;
  final LayoutShift shift;
  final AnimationController controller;

  @override
  _RenderShiftedBox createRenderObject(BuildContext context) =>
      _RenderShiftedBox(id: id, shift: shift, controller: controller);

  @override
  void updateRenderObject(
      BuildContext context, _RenderShiftedBox renderObject) {
    renderObject
      ..id = id
      ..shift = shift;
  }
}

class _RenderShiftedBox extends RenderProxyBox {
  _RenderShiftedBox({
    required Object id,
    required LayoutShift shift,
    required this.controller,
  })  : _id = id,
        _shift = shift;

  final AnimationController controller;

  /// Au-delà, ce n'est plus un titre qui se range mais une page qui change :
  /// le faire traverser l'écran ne dirait rien.
  static const double _farthest = 3000;

  Object _id;
  set id(Object value) {
    if (value == _id) return;
    if (attached) _shift._detach(_id, this);
    _id = value;
    if (attached) _shift._attach(_id, this);
  }

  LayoutShift _shift;
  set shift(LayoutShift value) {
    if (identical(value, _shift)) return;
    if (attached) _shift._detach(_id, this);
    _shift = value;
    if (attached) _shift._attach(_id, this);
  }

  /// D'où le morceau vient, par rapport à sa place : ce qui lui reste à
  /// parcourir quand l'animation commence.
  Offset _from = Offset.zero;

  /// L'animation est demandée mais n'a pas encore pris sa première image.
  bool _starting = false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    controller.addListener(markNeedsPaint);
    _shift._attach(_id, this);
  }

  @override
  void detach() {
    controller.removeListener(markNeedsPaint);
    _shift._detach(_id, this);
    super.detach();
  }

  Offset get _remaining {
    if (_from == Offset.zero) return Offset.zero;
    if (_starting) return _from;
    if (!controller.isAnimating) return Offset.zero;
    return _from * (1 - AppMotion.curve.transform(controller.value));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final place = _shift._placeOf(this);
    if (place != null) {
      final last = _shift._places[_id];
      _shift._places[_id] = place;
      if (last != null && _shift.enabled) {
        final moved = last - place;
        if (moved.distance > 0.5 && moved.distance < _farthest) {
          // Reparti de là où on le voit, pas de là où il allait : une
          // affiche déplacée deux fois de suite ne saute pas.
          _from = moved + _remaining;
          if (!_starting) {
            _starting = true;
            SchedulerBinding.instance.addPostFrameCallback((_) {
              _starting = false;
              if (attached) controller.forward(from: 0);
            });
            SchedulerBinding.instance.ensureVisualUpdate();
          }
        }
      }
    }
    // Le doigt, lui, vise la place d'arrivée et non le morceau encore en
    // route : il y sera dans un quart de seconde.
    super.paint(context, offset + _remaining);
  }
}
