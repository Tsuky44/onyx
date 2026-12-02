import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/my_request.dart';
import '../season_ranges.dart';
import 'my_request_status_pill.dart';

/// Les saisons d'une série qui n'en sont pas toutes au même point, sur une
/// seule ligne : une pastille par état, les saisons en plages. Quand la ligne
/// est pleine, « +N » dit combien de saisons elle ne montre pas. Le compte
/// entier reste dans l'infobulle, pour les lecteurs d'écran et dans la fiche.
class RequestSeasonPills extends StatelessWidget {
  const RequestSeasonPills({super.key, required this.seasons});

  final List<MyRequestSeason> seasons;

  @override
  Widget build(BuildContext context) {
    final groups = SeasonRanges.groups(seasons);
    final details = [for (final group in groups) SeasonRanges.detail(group)];
    return Semantics(
      container: true,
      label: details.join(', '),
      // L'infobulle répéterait mot pour mot ce que le lecteur d'écran dit.
      child: ExcludeSemantics(
        child: Tooltip(
          message: details.join('\n'),
          child: _PillLine(
            children: [
              for (final group in groups)
                MyRequestStatusPill(
                  status: group.status,
                  label: SeasonRanges.pill(group),
                  compact: true,
                ),
              for (var shown = 1; shown < groups.length; shown++)
                _MorePill(count: SeasonRanges.countFrom(groups, shown)),
            ],
          ),
        ),
      ),
    );
  }
}

/// « +21 » : les saisons que la ligne n'a pas la place de montrer.
class _MorePill extends StatelessWidget {
  const _MorePill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return RequestPillFrame(
      compact: true,
      // La hauteur de l'icône que les autres pastilles portent : sans elle,
      // celle-ci serait d'un demi-pixel plus basse que ses voisines.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: RequestPillFrame.iconSize),
        child: Align(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            tr('+{0}', [count]),
            maxLines: 1,
            style: RequestPillFrame.textStyle,
          ),
        ),
      ),
    );
  }
}

/// Des pastilles sur une seule ligne, jamais deux. [children] : les `n`
/// pastilles, puis les `n - 1` « +N » possibles (celui d'une pastille
/// montrée, de deux, et ainsi de suite).
///
/// Un rendu à part, parce que la carte est dans un `IntrinsicHeight` : un
/// `LayoutBuilder` n'y saurait pas donner sa hauteur, et la place laissée
/// dépend des boutons de décision, que la carte ne mesure pas. Ici la place se
/// lit à la mise en page, et la hauteur ne dépend pas d'elle.
class _PillLine extends MultiChildRenderObjectWidget {
  const _PillLine({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPillLine();
}

class _PillLineParentData extends ContainerBoxParentData<RenderBox> {
  bool shown = false;
}

class _RenderPillLine extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PillLineParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PillLineParentData> {
  static const double _gap = 6;

  int get _pillCount => (childCount + 1) ~/ 2;

  static _PillLineParentData _dataOf(RenderBox child) =>
      child.parentData! as _PillLineParentData;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PillLineParentData) {
      child.parentData = _PillLineParentData();
    }
  }

  /// Mesure la ligne dans [constraints]. [place] : range aussi les enfants.
  Size _arrange(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) layoutChild, {
    bool place = false,
  }) {
    final children = getChildrenAsList();
    if (children.isEmpty) return constraints.smallest;
    final pills = _pillCount;
    final available = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: available);
    final sizes = [for (final child in children) layoutChild(child, loose)];

    double width(int shown) {
      var total = 0.0;
      for (var i = 0; i < shown; i++) {
        total += sizes[i].width + (i > 0 ? _gap : 0);
      }
      if (shown < pills) total += _gap + sizes[pills + shown - 1].width;
      return total;
    }

    var shown = pills;
    while (shown > 1 && width(shown) > available) {
      shown--;
    }
    // Pas même la place d'une pastille entière et de son « +N » (téléphone
    // étroit, texte agrandi) : la pastille s'abrège, son icône dit l'état.
    if (shown < pills && width(shown) > available) {
      final room = math.max(0.0, available - _gap - sizes[pills].width);
      sizes[0] = layoutChild(children[0], BoxConstraints(maxWidth: room));
    }

    // La plus haute de toutes, montrées ou non : c'est ce que la hauteur
    // intrinsèque annonce, sans connaître la place.
    final height =
        sizes.fold(0.0, (tallest, size) => math.max(tallest, size.height));
    if (place) {
      var x = 0.0;
      for (var i = 0; i < children.length; i++) {
        final data = _dataOf(children[i]);
        data.shown = i < shown || (shown < pills && i == pills + shown - 1);
        if (!data.shown) continue;
        if (i > 0) x += _gap;
        data.offset = Offset(x, (height - sizes[i].height) / 2);
        x += sizes[i].width;
      }
    }
    return constraints.constrain(Size(width(shown), height));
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
  double computeMinIntrinsicWidth(double height) =>
      firstChild?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) {
    final pills = getChildrenAsList().take(_pillCount);
    var total = 0.0;
    for (final pill in pills) {
      total += pill.getMaxIntrinsicWidth(height) + (total > 0 ? _gap : 0);
    }
    return total;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => getChildrenAsList().fold(
      0.0,
      (tallest, child) =>
          math.max(tallest, child.getMaxIntrinsicHeight(width)));

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in getChildrenAsList()) {
      final data = _dataOf(child);
      if (data.shown) context.paintChild(child, data.offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in getChildrenAsList()) {
      final data = _dataOf(child);
      if (!data.shown) continue;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final child in getChildrenAsList()) {
      if (_dataOf(child).shown) visitor(child);
    }
  }
}
