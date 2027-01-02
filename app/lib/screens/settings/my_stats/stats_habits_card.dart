import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../widgets/my_stats/my_stats_insights.dart';
import '../widgets/settings_segmented.dart';
import 'my_stats_controller.dart';
import 'stats_deck.dart';
import 'stats_highlights.dart';
import 'stats_names.dart';
import 'stats_parts.dart';

/// Quand on regarde : une horloge de vingt-quatre heures, découpée par titre,
/// ou la semaine heure par heure.
class StatsHabitsCard extends StatelessWidget {
  const StatsHabitsCard({
    super.key,
    required this.controller,
    required this.dense,
  });

  final MyStatsController controller;
  final bool dense;

  /// Sous cette largeur, l'horloge prend toute la carte.
  static const double _momentsFrom = 285;

  @override
  Widget build(BuildContext context) => StatsCard(
        title: tr('Mes habitudes'),
        trailing: SettingsSegmented<bool>(
          dense: dense,
          value: controller.weekView,
          options: [(false, tr('Horloge')), (true, tr('Semaine'))],
          onChanged: controller.showWeek,
        ),
        child: controller.weekView
            ? _Week(controller: controller)
            : LayoutBuilder(
                builder: (context, constraints) => Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _Clock(controller: controller)),
                    if (constraints.maxWidth >= _momentsFrom) ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 118,
                        child: _Moments(
                          controller: controller,
                          bars: constraints.maxHeight >=
                              MediaQuery.textScalerOf(context).scale(200),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      );
}

StatsFilter _hours(Iterable<int> hours) => StatsFilter({StatsAxis.hour: hours});

class _Clock extends StatelessWidget {
  const _Clock({required this.controller});
  final MyStatsController controller;

  @override
  Widget build(BuildContext context) {
    final deck = controller.deck, hours = controller.tally.hours;
    final slots = deck.slotCount;
    final top = math.max(1, hours.max);
    final peak = hours.base.indexOf(hours.max);
    final pointed = controller.light?[StatsAxis.hour];
    final pinned = controller.pins[StatsAxis.hour];
    final shown = pointed?.length == 1
        ? pointed!.first
        : pinned?.length == 1
            ? pinned!.first
            : peak;
    final caption = pointed != null || pinned != null
        ? formatStat(controller.metric, hours.base[shown])
        : tr('pointe');

    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      final geometry = _ClockGeometry(size);
      void pointAt(Offset local, Offset global) {
        final hour = geometry.hourAt(local);
        if (hour == null) return controller.unpoint();
        controller.point(_hours([hour]),
            own: const [StatsAxis.hour], name: hoursName({hour}), at: global);
      }

      return Semantics(
        label: hours.max == 0
            ? tr('Aucune lecture sur cette période.')
            : tr('Heure de pointe : {0} h', [peak]),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (event) => pointAt(event.localPosition, event.position),
          onExit: (_) => controller.unpoint(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (details) {
              final hour = geometry.hourAt(details.localPosition);
              if (hour != null) controller.pin(_hours([hour]));
            },
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: StatsGlide(
                    cascade: 24,
                    values: [
                      for (final value in hours.base) value / top,
                      for (var slot = 0; slot < slots; slot++)
                        for (var h = 0; h < 24; h++)
                          controller.tally.hourSlots[h * slots + slot] / top,
                    ],
                    builder: (context, values) => CustomPaint(
                      painter: _ClockPainter(
                        geometry: geometry,
                        values: values,
                        pointed: pointed ?? pinned ?? const {},
                        colors: [
                          for (var s = 0; s < slots; s++) slotColor(deck, s),
                        ],
                        text: DefaultTextStyle.of(context).style,
                      ),
                    ),
                  ),
                ),
              ),
              if (hours.max > 0)
                IgnorePointer(
                  child: SizedBox(
                    width: geometry.inner * 1.6,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(tr('{0} h', [shown]),
                              style: TextStyle(
                                  fontSize: geometry.outer > 90
                                      ? AppType.title2
                                      : AppType.headline,
                                  height: 1.1,
                                  fontWeight: FontWeight.w800)),
                          Text(caption,
                              style: const TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: AppType.caption)),
                        ],
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
    });
  }
}

/// Minuit en haut, midi en bas.
class _ClockGeometry {
  _ClockGeometry(Size size)
      : center = size.center(Offset.zero),
        outer =
            math.max(20, math.min(size.width / 2 - 30, size.height / 2 - 17)) {
    inner = outer * 0.42;
  }

  final Offset center;
  final double outer;
  late final double inner;

  static const double step = math.pi / 12;
  static double angleOf(int hour) => hour * step - math.pi / 2;

  int? hourAt(Offset point) {
    final delta = point - center;
    if (delta.distance < inner * 0.6 || delta.distance > outer + 20) {
      return null;
    }
    final turn = (delta.direction + math.pi / 2) % (2 * math.pi);
    return (turn / step).floor() % 24;
  }
}

class _ClockPainter extends CustomPainter {
  _ClockPainter({
    required this.geometry,
    required this.values,
    required this.pointed,
    required this.colors,
    required this.text,
  });

  final _ClockGeometry geometry;

  /// Le tout de chaque heure, puis sa part éclairée titre par titre, en part du
  /// rayon.
  final List<double> values;
  final Set<int> pointed;
  final List<Color> colors;
  final TextStyle text;

  void _sector(Canvas canvas, int hour, double from, double to, Color color) {
    if (to - from < 0.2) return;
    const pad = 0.016;
    final start = _ClockGeometry.angleOf(hour) + pad;
    const sweep = _ClockGeometry.step - 2 * pad;
    final path = Path()
      ..arcTo(Rect.fromCircle(center: geometry.center, radius: to), start,
          sweep, true)
      ..arcTo(Rect.fromCircle(center: geometry.center, radius: from),
          start + sweep, -sweep, false)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final inner = geometry.inner, span = geometry.outer - inner;
    for (var hour = 0; hour < 24; hour++) {
      _sector(
          canvas,
          hour,
          inner,
          geometry.outer,
          pointed.contains(hour)
              ? AppColors.border
              : AppColors.surfaceElevated);
      _sector(canvas, hour, inner, inner + values[hour] * span,
          AppColors.statsUnlit);
      var at = inner;
      for (var s = 0; s < colors.length; s++) {
        final length = values[24 + s * 24 + hour] * span;
        if (length <= 0.05) continue;
        // Un pixel de la carte entre deux titres.
        final gap = at > inner && length > 2 ? 1.0 : 0.0;
        if (gap > 0) _sector(canvas, hour, at, at + gap, AppColors.surface);
        _sector(canvas, hour, at + gap, at + length, colors[s]);
        at += length;
      }
    }
    for (final (hour, offset) in const [
      (0, Offset(0, -9)),
      (6, Offset(18, 0)),
      (12, Offset(0, 9)),
      (18, Offset(-18, 0)),
    ]) {
      final label = TextPainter(
        text: TextSpan(
            text: tr('{0} h', [hour]),
            style: text.copyWith(
                color: AppColors.textSecondary,
                fontSize: AppType.caption,
                height: 1.2)),
        textDirection: TextDirection.ltr,
      )..layout();
      final angle = _ClockGeometry.angleOf(hour);
      final at = geometry.center +
          Offset(math.cos(angle), math.sin(angle)) * geometry.outer +
          offset;
      label.paint(canvas, at - Offset(label.width / 2, label.height / 2));
    }
  }

  @override
  bool shouldRepaint(_ClockPainter old) => true;
}

/// Les quatre moments de la journée et leur part.
class _Moments extends StatelessWidget {
  const _Moments({required this.controller, required this.bars});
  final MyStatsController controller;
  final bool bars;

  static const _order = [
    DayPart.night,
    DayPart.morning,
    DayPart.afternoon,
    DayPart.evening,
  ];

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (final part in _order) Expanded(child: _moment(part)),
        ],
      );

  Widget _moment(DayPart part) {
    final deck = controller.deck, tally = controller.tally;
    final hours = hoursOf(part);
    int sum(List<int> values) => hours.fold(0, (s, h) => s + values[h]);
    final base = sum(tally.hours.base), total = tally.hours.total;
    final share = formatShare(base, total);
    final span = hoursName(hours.toSet());
    final pinned = controller.pins[StatsAxis.hour];
    final element = _hours(hours);
    final slots = deck.slotCount;
    return StatsTarget(
      controller: controller,
      element: element,
      own: const [StatsAxis.hour],
      name: tr('{0}, {1}', [dayPartTitle(part), span]),
      label: tr('{0}, {1}', [dayPartTitle(part), share]),
      selected: pinned != null && hours.every(pinned.contains),
      onTap: () => controller.pin(element),
      child: StatsRowFrame(
        selected: pinned != null && hours.every(pinned.contains),
        dimmed: pinned != null && !hours.any(pinned.contains),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(dayPartTitle(part),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote,
                    height: 1.2,
                    fontWeight: FontWeight.w600)),
            Text(share,
                maxLines: 1,
                style: const TextStyle(
                    fontSize: AppType.headline,
                    height: 1.2,
                    fontWeight: FontWeight.w700)),
            if (bars) ...[
              const SizedBox(height: 4),
              StatsGlide(
                values: [
                  for (var s = 0; s < slots; s++)
                    total == 0
                        ? 0
                        : hours.fold<int>(0,
                                (v, h) => v + tally.hourSlots[h * slots + s]) /
                            total,
                ],
                builder: (_, values) => CustomPaint(
                  size: const Size(double.infinity, 4),
                  painter: _SharePainter(values,
                      [for (var s = 0; s < slots; s++) slotColor(deck, s)]),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Un filet découpé par titre.
class _SharePainter extends CustomPainter {
  _SharePainter(this.shares, this.colors);
  final List<double> shares;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(RRect.fromRectAndRadius(
        Offset.zero & size, Radius.circular(size.height / 2)));
    canvas.drawRect(
        Offset.zero & size, Paint()..color = AppColors.surfaceHover);
    var x = 0.0;
    for (final (i, share) in shares.indexed) {
      canvas.drawRect(Rect.fromLTWH(x, 0, share * size.width, size.height),
          Paint()..color = colors[i]);
      x += share * size.width;
    }
  }

  @override
  bool shouldRepaint(_SharePainter old) => true;
}

/// Sept jours de vingt-quatre heures. Une case prend la couleur du titre qu'on
/// y regarde le plus ; plus elle est vive, plus on a regardé.
class _Week extends StatelessWidget {
  const _Week({required this.controller});
  final MyStatsController controller;

  static const double _names = 34;
  static const double _hoursHeight = 18;

  /// Le titre le plus regardé d'une case ; « Autres titres » seulement quand
  /// aucun autre n'y est.
  static Color _dominant(StatsDeck deck, List<int> slots, int cell) {
    final count = deck.slotCount;
    int? best;
    var most = 0;
    for (var s = 0; s < count; s++) {
      final value = slots[cell * count + s];
      if (value > 0 && (best == null || (!deck.isOthers(s) && value > most))) {
        best = s;
        most = deck.isOthers(s) ? 0 : value;
      }
    }
    return slotColor(deck, best ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    final deck = controller.deck, tally = controller.tally;
    final week = tally.week;
    final top = math.max(1, week.max);
    const label = TextStyle(
        color: AppColors.textSecondary, fontSize: AppType.caption, height: 1.2);

    return LayoutBuilder(builder: (context, constraints) {
      final grid = Size(math.max(1, constraints.maxWidth - _names),
          math.max(1, constraints.maxHeight - _hoursHeight));
      int? cellAt(Offset p) {
        if (p.dx < 0 || p.dy < 0 || p.dx >= grid.width || p.dy >= grid.height) {
          return null;
        }
        return (p.dy / grid.height * 7).floor() * 24 +
            (p.dx / grid.width * 24).floor();
      }

      StatsFilter filterOf(int cell) => StatsFilter({
            StatsAxis.weekday: [cell ~/ 24],
            StatsAxis.hour: [cell % 24],
          });

      return Semantics(
        label: tr('Grille des heures de visionnage par jour de la semaine'),
        child: Column(children: [
          Expanded(
            child: Row(children: [
              SizedBox(
                width: _names,
                child: Column(children: [
                  for (var day = 0; day < 7; day++)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(weekdayShort(day),
                            maxLines: 1, softWrap: false, style: label),
                      ),
                    ),
                ]),
              ),
              Expanded(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onExit: (_) => controller.unpoint(),
                  onHover: (event) {
                    final cell = cellAt(event.localPosition);
                    if (cell == null) return controller.unpoint();
                    controller.point(filterOf(cell),
                        own: const [StatsAxis.weekday, StatsAxis.hour],
                        name: tr('{0}, {1}', [
                          weekdayName(cell ~/ 24),
                          hoursName({cell % 24}),
                        ]),
                        at: event.position);
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: (details) {
                      final cell = cellAt(details.localPosition);
                      if (cell != null) controller.pin(filterOf(cell));
                    },
                    child: StatsGlide(
                      cascade: 7 * 24,
                      values: [for (final value in week.lit) value / top],
                      builder: (_, values) => CustomPaint(
                        size: Size.infinite,
                        painter: _WeekPainter(
                          values: values,
                          lit: week.lit,
                          base: week.base,
                          colors: [
                            for (var cell = 0; cell < 7 * 24; cell++)
                              _dominant(deck, tally.weekSlots, cell),
                          ],
                          picked: (cell) =>
                              controller.pins
                                  .picks(StatsAxis.weekday, cell ~/ 24) &&
                              controller.pins.picks(StatsAxis.hour, cell % 24),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          SizedBox(
            height: _hoursHeight,
            child: Padding(
              padding: const EdgeInsets.only(left: _names),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final hour in const [0, 6, 12, 18, 23])
                    Text(tr('{0} h', [hour]), style: label),
                ],
              ),
            ),
          ),
        ]),
      );
    });
  }
}

class _WeekPainter extends CustomPainter {
  _WeekPainter({
    required this.values,
    required this.lit,
    required this.base,
    required this.colors,
    required this.picked,
  });

  final List<double> values;
  final List<int> lit;
  final List<int> base;
  final List<Color> colors;
  final bool Function(int cell) picked;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / 24, h = size.height / 7;
    for (var cell = 0; cell < 7 * 24; cell++) {
      final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(cell % 24 * w + 1, cell ~/ 24 * h + 1, w - 2, h - 2),
        const Radius.circular(3),
      );
      canvas.drawRRect(
          box,
          Paint()
            ..color = base[cell] > 0 && lit[cell] == 0
                ? AppColors.statsUnlit
                : AppColors.surfaceElevated);
      if (lit[cell] > 0) {
        canvas.drawRRect(
            box,
            Paint()
              ..color = colors[cell]
                  .withValues(alpha: 0.35 + 0.65 * values[cell].clamp(0, 1)));
      }
      if (picked(cell)) {
        canvas.drawRRect(
            box.deflate(1),
            Paint()
              ..color = AppColors.focus
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
      }
    }
  }

  @override
  bool shouldRepaint(_WeekPainter old) => true;
}
