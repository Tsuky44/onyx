import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// La place d'une carte sur une [SettingsFillGrid] : ses colonnes et ses
/// rangées, fin exclue.
@immutable
class GridArea {
  const GridArea(this.left, this.right, this.top, this.bottom);
  final int left, right, top, bottom;

  @override
  bool operator ==(Object other) =>
      other is GridArea &&
      left == other.left &&
      right == other.right &&
      top == other.top &&
      bottom == other.bottom;

  @override
  int get hashCode => Object.hash(left, right, top, bottom);
}

/// Des cartes sur une grille qui remplit la page : leurs bords s'alignent, en
/// bas comme sur les côtés.
///
/// Chaque rangée est au moins aussi haute que le contenu de ses cartes, puis
/// les rangées se partagent ce qui reste jusqu'à [minHeight] selon [rows]
/// (zéro : la rangée garde la hauteur de son contenu).
class SettingsFillGrid extends MultiChildRenderObjectWidget {
  const SettingsFillGrid({
    super.key,
    required this.columns,
    required this.rows,
    required this.gap,
    this.minHeight = 0,
    required List<SettingsFillCell> super.children,
  });

  final List<double> columns;
  final List<double> rows;
  final double gap;
  final double minHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFillGrid(columns, rows, gap, minHeight);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderFillGrid).update(columns, rows, gap, minHeight);
}

class SettingsFillCell extends ParentDataWidget<FillGridCellData> {
  const SettingsFillCell({
    super.key,
    required this.area,
    this.fixedMin,
    required super.child,
  });

  final GridArea area;

  /// La carte contient une liste qui défile : elle n'a pas de hauteur à elle,
  /// demande celle-ci au moins, et reçoit exactement celle de ses rangées.
  final double? fixedMin;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as FillGridCellData;
    if (data.area == area && data.fixedMin == fixedMin) return;
    data
      ..area = area
      ..fixedMin = fixedMin;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => SettingsFillGrid;
}

/// Publique parce que [SettingsFillCell] l'est ; rien d'autre ne s'en sert.
class FillGridCellData extends ContainerBoxParentData<RenderBox> {
  GridArea area = const GridArea(0, 1, 0, 1);
  double? fixedMin;
}

class _RenderFillGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, FillGridCellData>,
        RenderBoxContainerDefaultsMixin<RenderBox, FillGridCellData> {
  _RenderFillGrid(this._columns, this._rows, this._gap, this._minHeight);

  List<double> _columns;
  List<double> _rows;
  double _gap;
  double _minHeight;

  void update(
      List<double> columns, List<double> rows, double gap, double minHeight) {
    if (listEquals(columns, _columns) &&
        listEquals(rows, _rows) &&
        gap == _gap &&
        minHeight == _minHeight) {
      return;
    }
    _columns = columns;
    _rows = rows;
    _gap = gap;
    _minHeight = minHeight;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! FillGridCellData) {
      child.parentData = FillGridCellData();
    }
  }

  Iterable<(RenderBox, FillGridCellData)> get _cells sync* {
    var child = firstChild;
    while (child != null) {
      yield (child, child.parentData! as FillGridCellData);
      child = childAfter(child);
    }
  }

  /// Le départ de chaque piste, plus celui d'une piste imaginaire après la
  /// dernière.
  List<double> _starts(List<double> sizes) {
    final starts = [0.0];
    for (final size in sizes) {
      starts.add(starts.last + size + _gap);
    }
    return starts;
  }

  double _span(List<double> starts, int from, int to) =>
      starts[to] - starts[from] - _gap;

  @override
  void performLayout() {
    final parts = _columns.fold<double>(0, (sum, part) => sum + part);
    final usable =
        math.max(0.0, constraints.maxWidth - _gap * (_columns.length - 1));
    final lefts = _starts([for (final part in _columns) usable * part / parts]);
    double widthOf(FillGridCellData data) =>
        _span(lefts, data.area.left, data.area.right);

    // Ce que chaque carte demande : d'abord celles d'une seule rangée, puis les
    // autres, qui n'ajoutent que ce qui leur manque.
    final heights = List.filled(_rows.length, 0.0);
    final tall = <(FillGridCellData, double)>[];
    for (final (child, data) in _cells) {
      var wanted = data.fixedMin;
      if (wanted == null) {
        child.layout(BoxConstraints.tightFor(width: widthOf(data)),
            parentUsesSize: true);
        wanted = child.size.height;
      }
      if (data.area.bottom - data.area.top == 1) {
        heights[data.area.top] = math.max(heights[data.area.top], wanted);
      } else {
        tall.add((data, wanted));
      }
    }
    for (final (data, wanted) in tall) {
      final GridArea(:top, :bottom) = data.area;
      var missing = wanted - _gap * (bottom - top - 1);
      for (var row = top; row < bottom; row++) {
        missing -= heights[row];
      }
      _share(heights, missing, top, bottom);
    }
    final gaps = _gap * (_rows.length - 1);
    _share(heights, _minHeight - gaps - heights.fold(0, (sum, h) => sum + h), 0,
        _rows.length);

    final tops = _starts(heights);
    for (final (child, data) in _cells) {
      final width = widthOf(data);
      final height = _span(tops, data.area.top, data.area.bottom);
      // Une hauteur minimale quand la carte en a une à elle : sous une
      // contrainte serrée, elle deviendrait une frontière de mise en page, et
      // un contenu qui arrive plus tard ne ferait plus grandir sa rangée.
      child.layout(
        data.fixedMin == null
            ? BoxConstraints(
                minWidth: width, maxWidth: width, minHeight: height)
            : BoxConstraints.tightFor(width: width, height: height),
        parentUsesSize: true,
      );
      data.offset = Offset(lefts[data.area.left], tops[data.area.top]);
    }
    size = constraints.constrain(Size(constraints.maxWidth, tops.last - _gap));
  }

  /// Ajoute [extra] aux rangées de [from] à [to], selon leur part.
  void _share(List<double> heights, double extra, int from, int to) {
    if (extra <= 0) return;
    var parts = 0.0;
    for (var row = from; row < to; row++) {
      parts += _rows[row];
    }
    for (var row = from; row < to; row++) {
      heights[row] +=
          parts == 0 ? extra / (to - from) : extra * _rows[row] / parts;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
