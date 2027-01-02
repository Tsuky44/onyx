import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_focus.dart';
import 'my_stats_controller.dart';
import 'stats_deck.dart';

/// Les pièces communes aux cartes de « Mes stats ».

/// L'opacité d'un élément que le survol ou les filtres laissent de côté.
const double kStatsDimmed = 0.32;

class StatsCard extends StatelessWidget {
  const StatsCard({
    super.key,
    this.title,
    this.trailing,
    required this.child,
  });

  final String? title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final title = this.title, trailing = this.trailing;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null || trailing != null) ...[
              // La même hauteur avec ou sans commande : les titres s'alignent
              // d'une carte à l'autre.
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 32),
                child: LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: [
                      if (title != null)
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: AppType.callout,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      // Sur une ligne, un peu réduite s'il le faut : un texte
                      // agrandi ne pousse pas la commande hors de la carte.
                      if (trailing != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                              maxWidth: constraints.maxWidth *
                                  (title == null ? 1 : 0.7)),
                          child:
                              FittedBox(fit: BoxFit.scaleDown, child: trailing),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

/// Un élément qu'on survole, qu'on vise à la télécommande ou qu'on touche : il
/// met sa part en lumière dans toute la page, et OK ou un clic filtre dessus.
class StatsTarget extends StatelessWidget {
  const StatsTarget({
    super.key,
    required this.controller,
    required this.element,
    required this.own,
    required this.name,
    required this.label,
    required this.onTap,
    required this.child,
    this.selected = false,
    this.showRing = true,
    this.radius = 10,
  });

  final MyStatsController controller;

  /// Nul pour une commande qui ne désigne aucune lecture.
  final StatsFilter? element;

  /// Les axes que l'élément montre lui-même.
  final List<StatsAxis> own;

  /// En tête de l'infobulle.
  final String name;

  /// Pour un lecteur d'écran : le nom et la valeur.
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool showRing;
  final double radius;
  final Widget child;

  void _point(Offset at) {
    final element = this.element;
    if (element == null) return;
    controller.point(element, own: own, name: name, at: at);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (event) => _point(event.position),
      onExit: (_) => controller.unpoint(),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: TvFocusable(
            onSelect: onTap,
            focusScale: 1,
            showRing: showRing,
            borderRadius: BorderRadius.circular(radius),
            onFocusChange: (focused) {
              if (!focused) return controller.unpoint();
              final box = context.findRenderObject();
              if (box is! RenderBox || !box.hasSize) return;
              _point(box.localToGlobal(Offset(
                  box.size.width / 2, math.min(box.size.height / 2, 60))));
            },
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Fait glisser des valeurs vers leur cible : hauteurs de barres, cases,
/// totaux. Une nouvelle cible repart de ce qui est à l'écran ; une liste d'une
/// autre longueur (une autre période) recommence l'arrivée.
class StatsGlide extends StatefulWidget {
  const StatsGlide({
    super.key,
    required this.values,
    required this.builder,
    this.origin,
    this.cascade = 1,
  });

  final List<double> values;

  /// D'où partent les valeurs à l'arrivée ; zéro sinon.
  final List<double>? origin;

  /// La longueur d'une vague : les valeurs d'un même rang partent ensemble.
  final int cascade;
  final Widget Function(BuildContext context, List<double> values) builder;

  @override
  State<StatsGlide> createState() => _StatsGlideState();
}

class _StatsGlideState extends State<StatsGlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _run = AnimationController(vsync: this);
  late List<double> _from = _origin();
  late List<double> _to = widget.values;
  bool _entering = true;

  List<double> _origin() =>
      widget.origin ?? List.filled(widget.values.length, 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entering && !_run.isAnimating && _run.value == 0) _play();
  }

  @override
  void didUpdateWidget(StatsGlide old) {
    super.didUpdateWidget(old);
    if (listEquals(widget.values, _to)) return;
    final entering = widget.values.length != _to.length;
    _from = entering ? _origin() : _now();
    _to = widget.values;
    _entering = entering;
    _play();
  }

  void _play() {
    _run.duration = AppMotion.move(
        context, _entering ? AppMotion.chartEntrance : AppMotion.chart);
    if (_run.duration == Duration.zero) {
      _run.value = 1;
    } else {
      _run.forward(from: 0);
    }
  }

  List<double> _now() {
    final t = _run.value;
    if (t >= 1) return _to;
    return [
      for (var i = 0; i < _to.length; i++)
        _from[i] + (_to[i] - _from[i]) * _progress(i, t),
    ];
  }

  double _progress(int i, double t) {
    if (!_entering) return Curves.easeOutCubic.transform(t);
    final start = 0.5 * (i % widget.cascade) / widget.cascade;
    return Curves.easeOutCubic.transform(((t - start) / 0.5).clamp(0, 1));
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _run,
        builder: (context, _) => widget.builder(context, _now()),
      );
}

/// Un nombre qui défile jusqu'à sa valeur.
class StatsCount extends StatelessWidget {
  const StatsCount(this.value, {super.key, required this.format, this.style});

  final num value;
  final String Function(num value) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => StatsGlide(
        values: [value.toDouble()],
        builder: (_, values) => Text(format(values.first),
            maxLines: 1, softWrap: false, style: style),
      );
}

/// Des rangées qui se partagent la hauteur de la carte. Elles ne descendent pas
/// sous une hauteur lisible : quand tout ne tient pas, la liste défile
/// ([scrolls]) ou s'arrête à ce qui tient.
class StatsRows extends StatelessWidget {
  const StatsRows({
    super.key,
    required this.children,
    this.columns = 1,
    this.columnGap = 28,
    required this.minHeight,
    this.scrolls = false,
  });

  final List<Widget> children;
  final int columns;
  final double columnGap;
  final double minHeight;
  final bool scrolls;

  static const double _maxHeight = 72;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final height = constraints.maxHeight;
        final rows = (children.length / columns).ceil();
        final scale = math.max(
            1.0,
            MediaQuery.textScalerOf(context).scale(AppType.body) /
                AppType.body);
        final fitting = math.max(1, (height / (minHeight * scale)).floor());
        Widget row(int i) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < columns; c++) ...[
                  if (c > 0) SizedBox(width: columnGap),
                  Expanded(
                    child: i * columns + c < children.length
                        ? children[i * columns + c]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            );
        if (rows > fitting && scrolls) {
          return ListView.builder(
            primary: false,
            padding: EdgeInsets.zero,
            itemExtent: height / fitting,
            itemCount: rows,
            itemBuilder: (_, i) => row(i),
          );
        }
        final shown = math.min(rows, fitting);
        return Column(
          children: [
            for (var i = 0; i < shown; i++)
              SizedBox(
                height: math.min(_maxHeight * scale, height / shown),
                child: row(i),
              ),
          ],
        );
      });
}

/// Le fond et l'opacité d'une rangée, selon qu'elle est choisie, éclairée ou
/// laissée de côté.
class StatsRowFrame extends StatelessWidget {
  const StatsRowFrame({
    super.key,
    required this.child,
    this.selected = false,
    this.dimmed = false,
  });

  final Widget child;
  final bool selected;
  final bool dimmed;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        duration: AppMotion.fade(context),
        opacity: dimmed ? kStatsDimmed : 1,
        child: AnimatedContainer(
          duration: AppMotion.fade(context, AppMotion.micro),
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: selected ? 0.09 : 0),
            borderRadius: BorderRadius.circular(10),
          ),
          child: child,
        ),
      );
}

/// Un filet de progression : le tout en gris, la part éclairée en couleur.
class StatsMeter extends StatelessWidget {
  const StatsMeter({
    super.key,
    required this.value,
    this.ghost = 0,
    this.color = AppColors.progress,
    this.height = 4,
  });

  /// De 0 à 1.
  final double value;
  final double ghost;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => StatsGlide(
        values: [value, ghost],
        builder: (_, values) => CustomPaint(
          size: Size(double.infinity, height),
          painter: _MeterPainter(values[0], values[1], color),
        ),
      );
}

class _MeterPainter extends CustomPainter {
  _MeterPainter(this.value, this.ghost, this.color);
  final double value;
  final double ghost;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    void bar(double share, Color color) {
      if (share <= 0) return;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width * share.clamp(0, 1), size.height),
          Radius.circular(size.height / 2),
        ),
        Paint()..color = color,
      );
    }

    bar(1, AppColors.surfaceHover);
    bar(ghost, AppColors.statsUnlit);
    bar(value, color);
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.value != value || old.ghost != ghost || old.color != color;
}

/// Un nom, une valeur et leur filet.
class StatsLine extends StatelessWidget {
  const StatsLine({
    super.key,
    required this.name,
    required this.value,
    required this.share,
    this.ghost = 0,
    this.valueColor,
    this.detail,
    this.color = AppColors.progress,
  });

  final String name;
  final String value;
  final Color? valueColor;
  final String? detail;
  final double share;
  final double ghost;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: LayoutBuilder(builder: (context, constraints) {
                  final detail = this.detail;
                  final text = TextSpan(
                    style: DefaultTextStyle.of(context)
                        .style
                        .copyWith(fontSize: AppType.subhead, height: 1.3),
                    children: [
                      TextSpan(
                          text: name,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (detail != null)
                        TextSpan(
                            text: '  $detail',
                            style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: AppType.footnote)),
                    ],
                  );
                  // Une précision coupée n'apprend rien : elle s'efface.
                  final measure = TextPainter(
                    text: text,
                    textDirection: TextDirection.ltr,
                    textScaler: MediaQuery.textScalerOf(context),
                    maxLines: 1,
                  )..layout();
                  final fits = measure.width <= constraints.maxWidth;
                  measure.dispose();
                  return Text.rich(
                    fits
                        ? text
                        : TextSpan(
                            style: text.style,
                            children: [text.children!.first]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  );
                }),
              ),
              const SizedBox(width: 8),
              Text(value,
                  maxLines: 1,
                  style: TextStyle(
                      color: valueColor,
                      fontSize: AppType.subhead,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
          const SizedBox(height: 3),
          StatsMeter(value: share, ghost: ghost, color: color),
        ],
      );
}
