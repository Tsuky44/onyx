import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';

import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';

/// Les cartes des paramètres et leur mise en rangées.
///
/// Sur un écran large, une page de réglages tient dans l'écran : ses groupes
/// sont des cartes posées côte à côte plutôt qu'une longue colonne qu'on
/// fait défiler (ADR 2026-12-01-tsuky-parametres-en-cartes). Sur un
/// téléphone, il n'y a la place que d'une carte ; sur un téléviseur, Haut et
/// Bas doivent parcourir les réglages dans l'ordre sans sauter de colonne en
/// colonne (ADR-0121) : les cartes s'y empilent.

/// L'écart entre deux cartes, dans une rangée comme d'une rangée à l'autre.
const double kSettingsCardGap = 20;

/// L'écart des pages d'administration, qui prennent tout l'écran : des cartes
/// serrées plutôt que de larges marges qu'on traverse du regard.
const double kSettingsDenseCardGap = 12;

/// L'écart entre les cartes de la page qui l'englobe.
///
/// Une page d'administration ([SettingsPage.fill]) le resserre ; les pages de
/// l'utilisateur gardent [kSettingsCardGap].
class SettingsDensity extends InheritedWidget {
  const SettingsDensity({super.key, required this.gap, required super.child});

  final double gap;

  static double gapOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsDensity>()?.gap ??
      kSettingsCardGap;

  @override
  bool updateShouldNotify(SettingsDensity oldWidget) => gap != oldWidget.gap;
}

/// Une carte : le fond, les coins, et l'écart sous elle.
///
/// Le fond est un [Material] : les lignes de réglage y posent leur encre, et,
/// quand une [SettingsCardRow] lui impose la hauteur de sa voisine plus
/// haute, il la remplit entière.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 18),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: SettingsDensity.gapOf(context)),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Des cartes côte à côte, toutes à la hauteur de la plus haute.
///
/// [flex] dit la part de largeur de chacune (une carte de profil prend deux
/// parts, la sécurité à côté une seule). En dessous de [minWidth], et toujours
/// sur un téléviseur, elles s'empilent dans l'ordre.
class SettingsCardRow extends StatelessWidget {
  const SettingsCardRow({super.key, required this.children, this.flex});

  final List<Widget> children;
  final List<int>? flex;

  /// Sous cette largeur, deux cartes côte à côte n'ont plus la place d'une
  /// ligne de réglage avec sa commande.
  static const double minWidth = 720;

  @override
  Widget build(BuildContext context) {
    final flex = this.flex;
    assert(flex == null || flex.length == children.length,
        'Une part de largeur par carte.');
    if (children.length < 2 || TvScope.of(context)) return _stacked();
    final gap = SettingsDensity.gapOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < minWidth) return _stacked();
      return _EqualHeightRow(
        gap: gap,
        flex: flex ?? List.filled(children.length, 1),
        children: children,
      );
    });
  }

  Widget _stacked() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
}

/// Des colonnes de cartes, chacune empilée à sa hauteur.
///
/// Pour une page faite de cartes de hauteurs très différentes (le serveur :
/// trois services à côté d'un seul choix de sécurité), où une
/// [SettingsCardRow] laisserait de grands vides sous les plus courtes. En
/// dessous de [SettingsCardRow.minWidth], et toujours sur un téléviseur, les
/// colonnes s'empilent l'une après l'autre, dans l'ordre de lecture.
class SettingsCardColumns extends StatelessWidget {
  const SettingsCardColumns({
    super.key,
    required this.columns,
    this.flex,
    this.minColumnWidth,
    this.alignBottoms = false,
  });

  final List<List<Widget>> columns;
  final List<int>? flex;

  /// Les colonnes finissent au même niveau : la dernière carte de la plus
  /// courte s'étire jusqu'au bas de la plus longue. Pour une page en deux
  /// volets (une liste et sa fiche), où deux bas décalés se voient.
  final bool alignBottoms;

  /// La largeur sous laquelle une colonne n'a plus la place d'une ligne de
  /// réglage avec sa commande. Quand toutes n'y tiennent pas côte à côte, les
  /// colonnes se regroupent en moins de colonnes (la troisième passe sous la
  /// première…) plutôt que de s'empiler toutes : une page de l'utilisateur
  /// passe ainsi de trois colonnes à deux sur un écran moyen. Nul : seul
  /// [SettingsCardRow.minWidth] décide, comme avant.
  final double? minColumnWidth;

  /// Combien de colonnes tiennent dans [width] sans que la plus étroite
  /// passe sous [minColumnWidth] : toutes, avec leurs parts ([flex]), sinon
  /// moins, à parts égales. Une colonne d'une part à côté d'une de deux est la
  /// première à manquer de place.
  static int fitting(
    double width, {
    required int count,
    required List<int>? flex,
    required double minColumnWidth,
    required double gap,
  }) {
    for (var n = count; n >= 2; n--) {
      final parts = n == count && flex != null ? flex : List.filled(n, 1);
      final total = parts.fold<int>(0, (sum, part) => sum + part);
      final smallest = parts.reduce((a, b) => a < b ? a : b);
      final usable = width - gap * (n - 1);
      if (usable * smallest / total >= minColumnWidth) return n;
    }
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final flex = this.flex;
    assert(flex == null || flex.length == columns.length,
        'Une part de largeur par colonne.');
    Widget stacked() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final column in columns) ...column],
        );
    if (columns.length < 2 || TvScope.of(context)) return stacked();
    final gap = SettingsDensity.gapOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < SettingsCardRow.minWidth) return stacked();
      var shown = columns;
      var parts = flex;
      final min = minColumnWidth;
      if (min != null) {
        final fit = fitting(
          constraints.maxWidth,
          count: columns.length,
          flex: flex,
          minColumnWidth: min,
          gap: gap,
        );
        if (fit < 2) return stacked();
        if (fit < columns.length) {
          // Chaque colonne en trop va sous une colonne gardée, dans l'ordre :
          // la troisième sous la première, la quatrième sous la deuxième.
          shown = [
            for (var i = 0; i < fit; i++)
              [
                for (var j = i; j < columns.length; j += fit) ...columns[j],
              ],
          ];
          parts = null;
        }
      }
      if (alignBottoms) {
        return _EqualHeightRow(
          gap: gap,
          flex: parts ?? List.filled(shown.length, 1),
          children: [
            for (final column in shown) _LastCardFills(children: column),
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(
              flex: parts?[i] ?? 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: shown[i],
              ),
            ),
          ],
        ],
      );
    });
  }
}

class _EqualHeightRow extends MultiChildRenderObjectWidget {
  const _EqualHeightRow({
    required this.gap,
    required this.flex,
    required super.children,
  });

  final double gap;
  final List<int> flex;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualHeightRow(gap: gap, flex: flex);

  @override
  void updateRenderObject(
      BuildContext context, _RenderEqualHeightRow renderObject) {
    renderObject
      ..gap = gap
      ..flex = flex;
  }
}

class _RowParentData extends ContainerBoxParentData<RenderBox> {}

/// Deux passes : chaque carte se mesure à sa largeur, puis toutes reçoivent la
/// hauteur de la plus haute. Un `IntrinsicHeight` ferait le même travail, mais
/// les lignes de réglage passent par un `LayoutBuilder`, qui refuse de donner
/// sa hauteur intrinsèque.
class _RenderEqualHeightRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RowParentData> {
  _RenderEqualHeightRow({required double gap, required List<int> flex})
      : _gap = gap,
        _flex = flex;

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  List<int> _flex;
  set flex(List<int> value) {
    if (listEquals(value, _flex)) return;
    _flex = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowParentData) {
      child.parentData = _RowParentData();
    }
  }

  List<double> _widths(double available) {
    final total = _flex.fold<int>(0, (sum, part) => sum + part);
    final usable = math.max(0.0, available - _gap * (childCount - 1));
    return [for (final part in _flex) usable * part / total];
  }

  @override
  void performLayout() {
    final widths = _widths(constraints.maxWidth);
    var height = 0.0;
    var child = firstChild;
    var i = 0;
    while (child != null) {
      child.layout(BoxConstraints.tightFor(width: widths[i]),
          parentUsesSize: true);
      height = math.max(height, child.size.height);
      child = childAfter(child);
      i++;
    }
    // Une hauteur minimale, pas une hauteur imposée : sous une contrainte
    // serrée, la carte deviendrait une frontière de mise en page, et quand son
    // contenu arrive plus tard (les appareils, le code à deux étapes) elle se
    // remesurerait seule, sans que la rangée l'apprenne — elle débordait.
    var x = 0.0;
    var settled = height;
    child = firstChild;
    i = 0;
    while (child != null) {
      child.layout(
          BoxConstraints(
              minWidth: widths[i], maxWidth: widths[i], minHeight: height),
          parentUsesSize: true);
      settled = math.max(settled, child.size.height);
      (child.parentData! as _RowParentData).offset = Offset(x, 0);
      x += widths[i] + _gap;
      child = childAfter(child);
      i++;
    }
    size = constraints.constrain(Size(constraints.maxWidth, settled));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// Des cartes empilées dont la dernière prend la hauteur qui reste quand la
/// colonne en reçoit une minimale ([_EqualHeightRow]). Un `Column` garderait
/// le vide sous elle, et un `Expanded` demande une hauteur bornée, que la page
/// qui défile n'a pas.
class _LastCardFills extends MultiChildRenderObjectWidget {
  const _LastCardFills({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLastCardFills();
}

class _RenderLastCardFills extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RowParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowParentData) {
      child.parentData = _RowParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    var height = 0.0;
    var child = firstChild;
    while (child != null) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      (child.parentData! as _RowParentData).offset = Offset(0, height);
      height += child.size.height;
      child = childAfter(child);
    }
    final last = lastChild;
    final missing = constraints.minHeight - height;
    if (last != null && missing > 0) {
      last.layout(
          BoxConstraints(
              minWidth: width,
              maxWidth: width,
              minHeight: last.size.height + missing),
          parentUsesSize: true);
      height = (last.parentData! as _RowParentData).offset.dy +
          last.size.height;
    }
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
