import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Garde les lignes en place quand la largeur de la liste change.
///
/// Le volet qui s'ouvre resserre la liste : le texte au-dessus des lignes se
/// replie, la barre épinglée grandit, les lignes passent du tableau à deux
/// lignes de texte. Chacun décale ce qui suit, et la ligne qu'on vient de
/// toucher s'échappait sous le doigt. Le défilement se corrige ici, pendant la
/// mise en page : l'image où la largeur change est déjà juste.
///
/// Enveloppe la liste des lignes, de hauteur égale et au nombre de [count].
class StorageScrollAnchor extends SingleChildRenderObjectWidget {
  const StorageScrollAnchor({
    super.key,
    required this.count,
    required this.index,
    required this.open,
    required Widget sliver,
  }) : super(child: sliver);

  final int count;

  /// La ligne à ne pas bouger, celle du dernier titre ouvert. Nulle ou hors de
  /// vue, c'est la première en vue.
  final int? index;

  /// Le volet est ouvert. Fermé et tout en haut de la page, rien n'est à
  /// retenir : redimensionner la fenêtre y ferait défiler le titre.
  final bool open;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderStorageScrollAnchor(
        count: count,
        index: index,
        open: open,
        position: Scrollable.of(context).position,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _RenderStorageScrollAnchor)
      ..count = count
      ..index = index
      ..open = open
      ..position = Scrollable.of(context).position;
  }
}

class _RenderStorageScrollAnchor extends RenderProxySliver {
  _RenderStorageScrollAnchor({
    required this.count,
    required this.index,
    required this.open,
    required this.position,
  });

  // Lus à la mise en page seulement : les changer n'en demande pas une.
  int count;
  int? index;
  bool open;
  ScrollPosition position;

  /// En dessous, l'arrondi des calculs : rien qui se voie.
  static const double _tolerance = 0.01;

  double? _width;
  double _before = 0;
  double _extent = 0;
  double _bar = 0;
  double _view = 0;
  int _count = 0;

  /// La correction vient de partir : reste à voir si elle a collé la barre
  /// épinglée par-dessus la ligne tenue.
  bool _check = false;

  @override
  void performLayout() {
    super.performLayout();
    final child = geometry;
    if (child == null || child.scrollOffsetCorrection != null || count == 0) {
      return;
    }
    final before = constraints.precedingScrollExtent;
    final extent = child.scrollExtent / count;
    // Le bas de la barre épinglée, quand elle couvre les lignes.
    final bar = constraints.overlap <= 0
        ? 0.0
        : constraints.viewportMainAxisExtent -
            constraints.remainingPaintExtent +
            constraints.overlap;
    final resized = _width != null && _width != constraints.crossAxisExtent;
    // Hors de vue, les lignes n'ont rien à tenir, et une correction n'y
    // changerait pas leurs contraintes : le défilement la reprendrait sans fin.
    final seen =
        constraints.scrollOffset > 0 || constraints.remainingPaintExtent > 0;
    final held = resized &&
        seen &&
        _count == count &&
        (open || position.pixels > 0);
    final wanted = index;
    var shift = 0.0;
    var tail = 0.0;
    if (held) {
      tail = _tail;
      shift = _shift(before, extent, bar);
    } else if (_check) {
      _check = false;
      final y = before + (wanted ?? 0) * extent - position.pixels;
      if (y < bar) shift = y - bar;
    }
    _width = constraints.crossAxisExtent;
    _before = before;
    _extent = extent;
    _bar = bar;
    _view = constraints.viewportMainAxisExtent;
    _count = count;
    final correction =
        _bounded(shift, end: before + child.scrollExtent + tail);
    if (correction.abs() < _tolerance) {
      _check = false;
      return;
    }
    geometry = SliverGeometry(scrollOffsetCorrection: correction);
  }

  /// Ce qui suit les lignes, d'après la mise en page d'avant ; nul si rien ne
  /// défilait.
  double get _tail {
    if (!position.hasContentDimensions || position.maxScrollExtent <= 0) {
      return 0;
    }
    final end = _before + _extent * _count;
    return math.max(0.0, position.maxScrollExtent + _view - end);
  }

  /// De combien le défilement doit bouger pour que la ligne tenue reste où elle
  /// est, les lignes commençant maintenant à [before] et mesurant [extent].
  double _shift(double before, double extent, double bar) {
    final anchor = _anchor;
    final shift = before - _before + anchor * (extent - _extent);
    // La barre épinglée a grandi : la ligne ouverte, qu'on voyait en entier, ne
    // doit pas finir dessous.
    final y = _before + anchor * _extent - position.pixels;
    _check = anchor == index && y >= _bar - _tolerance;
    return _check && y < bar ? shift - (bar - y) : shift;
  }

  /// [shift] sans sortir de la page : ni un vide au-dessus de son début, ni un
  /// au-dessous de [end], sa fin.
  double _bounded(double shift, {required double end}) {
    if (shift < 0) return math.max(shift, -math.max(0.0, position.pixels));
    final room = end - constraints.viewportMainAxisExtent - position.pixels;
    return math.min(shift, math.max(0.0, room));
  }

  /// La ligne qui ne doit pas bouger, d'après la mise en page d'avant.
  int get _anchor {
    if (_extent <= 0) return 0;
    final top = position.pixels - _before;
    final wanted = index;
    if (wanted != null) {
      final y = wanted * _extent - top;
      if (y > -_extent && y < constraints.viewportMainAxisExtent) return wanted;
    }
    return (top / _extent).ceil().clamp(0, count - 1);
  }
}
