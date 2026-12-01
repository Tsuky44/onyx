import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// La ligne d'outils de la liste : les filtres, la recherche à leur droite,
/// « Actualiser », et le nombre de résultats tout à droite.
///
/// La recherche prend la place qui reste, entre une largeur où son invite se lit
/// en entier et une où elle cesserait d'être un champ. Quand la place manque
/// (volet ouvert, filtres posés, texte agrandi), la ligne se replie au lieu de
/// tronquer : la recherche descend sous les filtres, puis les résultats sous
/// elle.
///
/// Un rendu à part : ce qui reste à la recherche dépend de la largeur réelle des
/// puces, qu'aucune combinaison de `Row` et de `Wrap` ne sait lui donner.
class StorageToolbarFlow extends MultiChildRenderObjectWidget {
  StorageToolbarFlow({
    super.key,
    required List<Widget> filters,
    required Widget search,
    required Widget refresh,
    required Widget results,
    this.scale = 1,
  }) : super(children: [...filters, search, refresh, results]);

  /// L'agrandissement du texte : l'invite de la recherche grandit avec lui.
  final double scale;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderStorageToolbar(scale);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _RenderStorageToolbar).scale = scale;
  }
}

class _StorageToolbarData extends ContainerBoxParentData<RenderBox> {}

class _RenderStorageToolbar extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StorageToolbarData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StorageToolbarData> {
  _RenderStorageToolbar(this._scale);

  static const double _gap = 8;
  static const double _resultsGap = 16;
  static const double _searchMin = 236;
  static const double _searchMax = 360;

  double _scale;
  set scale(double value) {
    if (_scale == value) return;
    _scale = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StorageToolbarData) {
      child.parentData = _StorageToolbarData();
    }
  }

  /// Mesure la ligne dans [constraints]. [place] : range aussi les enfants.
  Size _arrange(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) layoutChild, {
    bool place = false,
  }) {
    final children = getChildrenAsList();
    final width = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: width);
    final filterCount = children.length - 3;
    final searchAt = filterCount;
    final refreshAt = filterCount + 1;
    final resultsAt = filterCount + 2;

    final sizes = List<Size>.filled(children.length, Size.zero);
    for (var i = 0; i < children.length; i++) {
      if (i != searchAt) sizes[i] = layoutChild(children[i], loose);
    }
    final refreshWidth = sizes[refreshAt].width;
    final resultsWidth = sizes[resultsAt].width;

    // Les filtres, autant de lignes qu'il leur en faut.
    final lines = <List<int>>[[]];
    final left = List<double>.filled(children.length, 0);
    var x = 0.0;
    for (var i = 0; i < filterCount; i++) {
      final start = x == 0 ? 0.0 : x + _gap;
      if (x > 0 && start + sizes[i].width > width) {
        lines.add([]);
        left[i] = 0;
      } else {
        left[i] = start;
      }
      lines.last.add(i);
      x = left[i] + sizes[i].width;
    }

    // La recherche, à leur suite si tout ce qui la suit y tient aussi.
    final tail = _gap + refreshWidth + _resultsGap + resultsWidth;
    final searchMin = math.min(
        _searchMin * _scale, math.max(0.0, width - _gap - refreshWidth));
    var lead = x == 0 ? 0.0 : x + _gap;
    if (lead > 0 && lead + searchMin + tail > width) {
      lines.add([]);
      lead = 0;
    }
    final besideResults = lead + searchMin + tail <= width;
    final room = besideResults
        ? width - lead - tail
        : width - lead - _gap - refreshWidth;
    // `clamp` rend un `num` : sans `toDouble`, la largeur ne passe pas le
    // typage de `BoxConstraints`.
    final searchWidth = room
        .clamp(searchMin, math.max(searchMin, _searchMax * _scale))
        .toDouble();
    sizes[searchAt] = layoutChild(
        children[searchAt], BoxConstraints.tightFor(width: searchWidth));
    left[searchAt] = lead;
    left[refreshAt] = lead + searchWidth + _gap;
    lines.last.addAll([searchAt, refreshAt]);
    if (!besideResults) lines.add([]);
    lines.last.add(resultsAt);
    left[resultsAt] = width - resultsWidth;

    var y = 0.0;
    for (final line in lines) {
      if (y > 0) y += _gap;
      final height = line.fold(
          0.0, (tallest, i) => math.max(tallest, sizes[i].height));
      if (place) {
        for (final i in line) {
          (children[i].parentData! as _StorageToolbarData).offset =
              Offset(left[i], y + (height - sizes[i].height) / 2);
        }
      }
      y += height;
    }
    return constraints.constrain(Size(width, y));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _arrange(
      constraints, (child, constraints) => child.getDryLayout(constraints));

  @override
  void performLayout() {
    size = _arrange(
      constraints,
      (child, constraints) {
        child.layout(constraints, parentUsesSize: true);
        return child.size;
      },
      place: true,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
