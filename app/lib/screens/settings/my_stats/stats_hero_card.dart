import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../widgets/settings_ui.dart' show formatShortDate, formatWatchTime;
import 'my_stats_controller.dart';
import 'stats_deck.dart';
import 'stats_geometry.dart';
import 'stats_names.dart';
import 'stats_parts.dart';
import 'stats_tally.dart';

/// Le total, les chiffres clés et une barre par jour, découpée par titre. On
/// glisse d'une barre à l'autre pour choisir des jours.
class StatsHeroCard extends StatelessWidget {
  const StatsHeroCard({
    super.key,
    required this.controller,
    required this.size,
    required this.showDetails,
  });

  final MyStatsController controller;

  /// La taille du grand total.
  final double size;

  /// Les précisions sous les chiffres clés ; sans, sur un téléphone et de loin.
  final bool showDetails;

  /// En dessous, des barres ne se lisent plus : c'est le haut qui rétrécit.
  static const double _minChart = 90;

  @override
  Widget build(BuildContext context) => StatsCard(
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: math.max(0, constraints.maxHeight - _minChart)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topLeft,
                  child:
                      SizedBox(width: constraints.maxWidth, child: _figures()),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(child: _Bars(controller: controller)),
            ],
          ),
        ),
      );

  Widget _figures() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 24,
            runSpacing: 10,
            children: [
              _Total(controller: controller, size: size),
              _KeyFigures(controller: controller, showDetails: showDetails),
            ],
          ),
          const SizedBox(height: 4),
          _Context(controller: controller),
        ],
      );
}

class _Total extends StatelessWidget {
  const _Total({required this.controller, required this.size});
  final MyStatsController controller;
  final double size;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              controller.metric == StatsMetric.time
                  ? tr('Temps regardé')
                  : tr('Lectures'),
              style: _quiet),
          StatsCount(
            controller.tally.total,
            format: (value) => formatStat(controller.metric, value),
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.035 * size,
              height: 1.1,
            ),
          ),
        ],
      );
}

const TextStyle _quiet = TextStyle(
    color: AppColors.textSecondary,
    fontSize: AppType.subhead,
    fontWeight: FontWeight.w600);

/// Sous le total : la moyenne, avec le trait qui la montre dans le graphique,
/// et la comparaison avec la période d'avant.
class _Context extends StatelessWidget {
  const _Context({required this.controller});
  final MyStatsController controller;

  String? _comparison() {
    final deck = controller.deck;
    final playing = controller.replayBin;
    if (playing != null) {
      return tr(
          'au {0}', [formatShortDate(deck.dateOf(deck.bins[playing].last))]);
    }
    if (controller.pins[StatsAxis.day] != null) return null;
    if (controller.personal.allTime) {
      final first = controller.personal.firstPlay;
      return first == null
          ? null
          : tr('depuis le {0}', [LocaleFormats.longDate(first)]);
    }
    if (!deck.hasPrevious) return null;
    final delta = controller.tally.total - controller.tally.previous;
    if (controller.metric == StatsMetric.time ? delta.abs() < 60 : delta == 0) {
      return tr('Autant que la période d’avant');
    }
    final amount = formatStat(controller.metric, delta.abs());
    return delta > 0
        ? tr('{0} de plus que la période d’avant', [amount])
        : tr('{0} de moins que la période d’avant', [amount]);
  }

  String _mean() {
    final tally = controller.tally;
    final mean = tally.fullBins.fold<int>(0, (s, v) => s + v) /
        controller.deck.bins.length;
    final amount = controller.metric == StatsMetric.time
        ? formatStat(StatsMetric.time, mean)
        : LocaleFormats.decimal(mean.toStringAsFixed(1));
    return switch (controller.deck.step) {
      StatsStep.day => tr('Moyenne : {0} par jour', [amount]),
      StatsStep.week => tr('Moyenne : {0} par semaine', [amount]),
      StatsStep.month => tr('Moyenne : {0} par mois', [amount]),
    };
  }

  @override
  Widget build(BuildContext context) {
    final comparison = _comparison();
    return Wrap(
      spacing: 16,
      runSpacing: 2,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18,
              height: 2,
              child: CustomPaint(painter: _DashPainter()),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(_mean(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _quiet.copyWith(color: AppColors.textPrimary)),
            ),
          ],
        ),
        if (comparison != null) Text(comparison, style: _quiet),
      ],
    );
  }
}

class _KeyFigures extends StatelessWidget {
  const _KeyFigures({required this.controller, required this.showDetails});
  final MyStatsController controller;
  final bool showDetails;

  @override
  Widget build(BuildContext context) {
    final tally = controller.tally;
    final finished = tally.shows
        .where((title) => controller.deck.titles[title].finished)
        .length;
    final average = tally.plays == 0
        ? ''
        : tr('{0} en moyenne', [formatWatchTime(tally.seconds ~/ tally.plays)]);
    final streak = controller.personal;
    String whole(num value) => formatStat(StatsMetric.plays, value);
    final figures = [
      controller.metric == StatsMetric.time
          ? (tr('Lectures'), tally.plays, whole, average)
          : (
              tr('Temps regardé'),
              tally.seconds,
              (num v) => formatStat(StatsMetric.time, v),
              average
            ),
      (
        tr('Films vus'),
        tally.movies.length,
        whole,
        tally.moviePlays > tally.movies.length
            ? trPlural(tally.moviePlays, '{0} lecture', '{0} lectures')
            : ''
      ),
      (
        tr('Épisodes vus'),
        tally.episodes.length,
        whole,
        tally.shows.isEmpty
            ? ''
            : trPlural(tally.shows.length, 'de {0} série', 'de {0} séries')
      ),
      (
        tr('Séries finies'),
        finished,
        whole,
        tally.shows.isEmpty ? '' : tr('sur {0}', [tally.shows.length])
      ),
      (
        tr('Jours d’affilée'),
        streak.streakCurrent,
        whole,
        tr('record {0}', [streak.streakBest])
      ),
    ];
    return Wrap(
      spacing: 20,
      runSpacing: 8,
      children: [
        for (final (label, value, format, detail) in figures)
          MergeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w600)),
                StatsCount(value,
                    format: format,
                    style: const TextStyle(
                        fontSize: AppType.title2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        height: 1.3)),
                if (showDetails)
                  Text(detail,
                      style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.caption)),
              ],
            ),
          ),
      ],
    );
  }
}

const double _axisWidth = 40;
const double _axisHeight = 22;
const List<int> _timeSteps = [
  600, 1200, 1800, 3600, 7200, 10800, 18000, 36000, 72000, 180000, 360000, //
];
const List<int> _playSteps = [1, 2, 5, 10, 20, 50, 100];

class _Bars extends StatelessWidget {
  const _Bars({required this.controller});
  final MyStatsController controller;

  @override
  Widget build(BuildContext context) {
    final deck = controller.deck, tally = controller.tally;
    final count = deck.bins.length, slots = deck.slotCount;
    final peak = math.max(1, tally.fullBins.fold(0, math.max));
    final range = controller.range;
    final pinned = controller.pins[StatsAxis.day];
    final chosen = range != null
        ? (range.from, range.to)
        : pinned != null
            ? (
                deck.binOfDay[pinned.reduce(math.min)],
                deck.binOfDay[pinned.reduce(math.max)]
              )
            : null;
    final lightDays = controller.light?[StatsAxis.day];

    return LayoutBuilder(builder: (context, constraints) {
      final plot = math.max(1.0, constraints.maxWidth - _axisWidth);
      // La place de l'étiquette du plus haut, quelle que soit la hauteur.
      final height = math.max(1.0, constraints.maxHeight - _axisHeight);
      final headroom = MediaQuery.textScalerOf(context).scale(20) / height;
      final top = peak / (1 - headroom.clamp(0.08, 0.4));
      int binAt(double dx) => (dx / plot * count).floor().clamp(0, count - 1);
      void drag(Offset local, Offset global, {bool start = false}) =>
          controller.select(binAt(local.dx),
              start: start,
              name: (from, to) => daysName(deck, deck.daysOf(from, to)),
              at: global);

      return Stack(children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: StatsGlide(
              cascade: count,
              values: [
                // Barre par barre, pour que l'arrivée balaie la période.
                for (final value in tally.bins.base) value / top,
                for (var slot = 0; slot < slots; slot++)
                  for (var bin = 0; bin < count; bin++)
                    tally.binSlots[bin * slots + slot] / top,
              ],
              builder: (context, values) => CustomPaint(
                painter: _BarsPainter(
                  controller: controller,
                  values: values,
                  top: top,
                  chosen: chosen,
                  cursor: lightDays == null
                      ? null
                      : (
                          deck.binOfDay[lightDays.reduce(math.min)],
                          deck.binOfDay[lightDays.reduce(math.max)]
                        ),
                  text: DefaultTextStyle.of(context).style,
                  scaler: MediaQuery.textScalerOf(context),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          left: _axisWidth,
          bottom: _axisHeight,
          child: GestureDetector(
            onHorizontalDragStart: (details) => drag(
                details.localPosition, details.globalPosition,
                start: true),
            onHorizontalDragUpdate: (details) =>
                drag(details.localPosition, details.globalPosition),
            onHorizontalDragEnd: (_) => controller.endSelection(),
            onHorizontalDragCancel: () => controller.endSelection(keep: false),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var bin = 0; bin < count; bin++)
                  Expanded(child: _target(deck, tally, bin)),
              ],
            ),
          ),
        ),
      ]);
    });
  }

  Widget _target(StatsDeck deck, StatsTally tally, int bin) {
    final name = binName(deck, bin);
    final element = StatsFilter({StatsAxis.day: deck.daysOf(bin, bin)});
    return StatsTarget(
      controller: controller,
      element: element,
      own: const [StatsAxis.day],
      name: name,
      label: tr('{0} · {1}',
          [name, formatStat(controller.metric, tally.bins.base[bin])]),
      selected: controller.pins[StatsAxis.day]?.contains(deck.bins[bin].last) ??
          false,
      showRing: false,
      onTap: () => controller.pin(element),
      child: const SizedBox.expand(),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.controller,
    required this.values,
    required this.top,
    required this.chosen,
    required this.cursor,
    required this.text,
    required this.scaler,
  })  : deck = controller.deck,
        full = controller.tally.fullBins,
        metric = controller.metric,
        playing = controller.replaying;

  final MyStatsController controller;
  final StatsDeck deck;
  final List<int> full;
  final StatsMetric metric;
  final bool playing;

  /// D'abord le tout de chaque barre, puis sa part éclairée, titre par titre ;
  /// en part de [top].
  final List<double> values;
  final double top;
  final (int, int)? chosen;
  final (int, int)? cursor;
  final TextStyle text;
  final TextScaler scaler;

  TextPainter _label(String value,
          {Color color = AppColors.textSecondary,
          double size = AppType.caption,
          FontWeight weight = FontWeight.w500}) =>
      TextPainter(
        text: TextSpan(
            text: value,
            style: text.copyWith(
                color: color, fontSize: size, fontWeight: weight, height: 1.2)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final count = deck.bins.length;
    final width = size.width - _axisWidth, height = size.height - _axisHeight;
    if (width <= 0 || height <= 0) return;
    final slot = width / count;
    final bar = (slot - (slot > 8 ? 3 : 1)).clamp(1.0, 26.0);
    double left(int bin) => _axisWidth + bin * slot + (slot - bar) / 2;

    void band((int, int) bins, Color color) => canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(_axisWidth + bins.$1 * slot, 0,
                _axisWidth + (bins.$2 + 1) * slot, height),
            const Radius.circular(6)),
        Paint()..color = color);
    if (chosen case final bins?) {
      band(bins, AppColors.primary.withValues(alpha: 0.14));
    } else if (cursor case final bins?) {
      band(bins, Colors.white.withValues(alpha: 0.06));
    }

    // L'échelle, en retrait.
    final step =
        axisStep(top, metric == StatsMetric.time ? _timeSteps : _playSteps);
    final line = Paint()..color = AppColors.border.withValues(alpha: 0.7);
    for (var value = 0; value <= top; value += step) {
      final y = height - value / top * height;
      canvas.drawRect(Rect.fromLTWH(0, y - 0.5, size.width, 1), line);
      if (value == 0) continue;
      final label = _label(formatStat(metric, value));
      label.paint(canvas, Offset(0, y - label.height - 1));
    }

    final slots = deck.slotCount;
    final gap = Paint()..color = AppColors.surface;
    for (var bin = 0; bin < count; bin++) {
      final tall = values[bin] * height;
      final x = left(bin);
      if (tall <= 0.2) continue;
      canvas.save();
      canvas.clipRRect(RRect.fromRectAndCorners(
        Rect.fromLTWH(x, height - tall, bar, tall),
        topLeft: Radius.circular(math.min(4, bar / 2)),
        topRight: Radius.circular(math.min(4, bar / 2)),
      ));
      canvas.drawRect(Rect.fromLTWH(x, height - tall, bar, tall),
          Paint()..color = AppColors.statsUnlit);
      // Les titres empilés, du plus regardé au moins regardé, séparés d'un
      // trait de la couleur de la carte.
      var y = height;
      for (var s = 0; s < slots; s++) {
        final part = values[count + s * count + bin] * height;
        if (part <= 0.05) continue;
        if (y < height - 0.5) {
          canvas.drawRect(Rect.fromLTWH(x, y - part, bar, part + 1), gap);
        }
        final inset = y < height - 0.5 && part > 2 ? 1.0 : 0.0;
        canvas.drawRect(Rect.fromLTWH(x, y - part, bar, part - inset),
            Paint()..color = slotColor(deck, s));
        y -= part;
      }
      canvas.restore();
    }

    _mean(canvas, size, height);
    _peak(canvas, size, height, slot);
    _days(canvas, size, width, slot);
  }

  void _mean(Canvas canvas, Size size, double height) {
    final mean = full.fold<int>(0, (s, v) => s + v) / full.length;
    if (mean <= 0) return;
    _dash(canvas, Offset(_axisWidth, height - mean / top * height),
        size.width - _axisWidth);
  }

  /// Le plus haut porte son chiffre ; les autres se lisent au survol.
  void _peak(Canvas canvas, Size size, double height, double slot) {
    final best = full.indexOf(full.fold(0, math.max));
    if (playing || full[best] == 0) return;
    final label = _label(formatStat(metric, full[best]),
        color: AppColors.textPrimary,
        size: AppType.footnote,
        weight: FontWeight.w700);
    final x = (_axisWidth + (best + 0.5) * slot - label.width / 2)
        .clamp(_axisWidth, math.max(_axisWidth, size.width - label.width))
        .toDouble();
    label.paint(
        canvas,
        Offset(
            x,
            math.max(
                0, height - full[best] / top * height - label.height - 3)));
  }

  void _days(Canvas canvas, Size size, double width, double slot) {
    final count = deck.bins.length;
    String name(int bin) {
      final day = deck.dateOf(deck.bins[bin].last);
      return deck.step == StatsStep.month
          ? LocaleFormats.monthYear(day)
          : formatShortDate(day);
    }

    final room = scaler.scale(deck.step == StatsStep.month ? 130 : 92);
    final labels = math.min(count, math.max(2, (width / room).floor()));
    if (count == 1) {
      final only = _label(name(0));
      only.paint(
          canvas,
          Offset(_axisWidth + (width - only.width) / 2,
              size.height - only.height));
      return;
    }
    for (var i = 0; i < labels; i++) {
      final bin = (i * (count - 1) / (labels - 1)).round();
      final label = _label(name(bin));
      final x = (_axisWidth + (bin + 0.5) * slot - label.width / 2)
          .clamp(_axisWidth, math.max(_axisWidth, size.width - label.width))
          .toDouble();
      label.paint(canvas, Offset(x, size.height - label.height));
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}

void _dash(Canvas canvas, Offset from, double width) {
  final paint = Paint()
    ..color = AppColors.textSecondary
    ..strokeWidth = 1.5;
  for (var x = 0.0; x < width; x += 7) {
    canvas.drawLine(
        from.translate(x, 0), from.translate(math.min(x + 4, width), 0), paint);
  }
}

/// Le pointillé de la moyenne, dans sa légende.
class _DashPainter extends CustomPainter {
  const _DashPainter();
  @override
  void paint(Canvas canvas, Size size) =>
      _dash(canvas, Offset(0, size.height / 2), size.width);
  @override
  bool shouldRepaint(_DashPainter old) => false;
}
