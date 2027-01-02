import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_type.dart';
import 'my_stats_controller.dart';
import 'stats_geometry.dart';
import 'stats_habits_card.dart';
import 'stats_hero_card.dart';
import 'stats_progress_card.dart';
import 'stats_records_card.dart';
import 'stats_table.dart';
import 'stats_taste_card.dart';
import 'stats_tip.dart';
import 'stats_titles_card.dart';

/// Le support de la page, qui décide de la taille des rangées et du texte.
enum StatsDevice { desktop, tv, touch }

enum _Card { hero, habits, titles, progress, taste, records }

/// Une carte sur la grille : ses colonnes (sur douze) et ses rangées, fin
/// exclue.
typedef _Place = ({int left, int right, int top, int bottom});

class _Layout {
  const _Layout(this.rows, this.places);
  final List<({double min, double flex})> rows;
  final Map<_Card, _Place> places;

  /// Une carte par rangée : le téléphone.
  static const phone = _Layout([
    (min: 440, flex: 1),
    (min: 440, flex: 1),
    (min: 420, flex: 1),
    (min: 330, flex: 1),
    (min: 380, flex: 1),
    (min: 400, flex: 1),
  ], {
    _Card.hero: (left: 0, right: 12, top: 0, bottom: 1),
    _Card.titles: (left: 0, right: 12, top: 1, bottom: 2),
    _Card.progress: (left: 0, right: 12, top: 2, bottom: 3),
    _Card.habits: (left: 0, right: 12, top: 3, bottom: 4),
    _Card.taste: (left: 0, right: 12, top: 4, bottom: 5),
    _Card.records: (left: 0, right: 12, top: 5, bottom: 6),
  });

  static const tablet = _Layout([
    (min: 320, flex: 1),
    (min: 380, flex: 1.2),
    (min: 300, flex: 1),
    (min: 190, flex: .6),
  ], {
    _Card.hero: (left: 0, right: 12, top: 0, bottom: 1),
    _Card.titles: (left: 0, right: 7, top: 1, bottom: 2),
    _Card.progress: (left: 7, right: 12, top: 1, bottom: 2),
    _Card.habits: (left: 0, right: 6, top: 2, bottom: 3),
    _Card.taste: (left: 6, right: 12, top: 2, bottom: 3),
    _Card.records: (left: 0, right: 12, top: 3, bottom: 4),
  });

  /// Deux rangées : un téléviseur, une petite fenêtre. Les records passent dans
  /// la carte des goûts.
  static const two = _Layout([
    (min: 250, flex: 1),
    (min: 270, flex: 1.12),
  ], {
    _Card.hero: (left: 0, right: 8, top: 0, bottom: 1),
    _Card.habits: (left: 8, right: 12, top: 0, bottom: 1),
    _Card.titles: (left: 0, right: 5, top: 1, bottom: 2),
    _Card.progress: (left: 5, right: 8, top: 1, bottom: 2),
    _Card.taste: (left: 8, right: 12, top: 1, bottom: 2),
  });

  static const three = _Layout([
    (min: 290, flex: 1),
    (min: 216, flex: .72),
    (min: 200, flex: .56),
  ], {
    _Card.hero: (left: 0, right: 8, top: 0, bottom: 1),
    _Card.habits: (left: 8, right: 12, top: 0, bottom: 1),
    _Card.titles: (left: 0, right: 5, top: 1, bottom: 3),
    _Card.progress: (left: 5, right: 8, top: 1, bottom: 3),
    _Card.taste: (left: 8, right: 12, top: 1, bottom: 2),
    _Card.records: (left: 8, right: 12, top: 2, bottom: 3),
  });

  static _Layout of(StatsDevice device, double width, double height) {
    if (width < 700) return phone;
    if (device == StatsDevice.tv) return two;
    if (width < (device == StatsDevice.desktop ? 940 : 1000)) return tablet;
    // Trois rangées seulement quand les records s'y lisent en entier.
    return width >= 1400 && height >= 730 ? three : two;
  }
}

/// Les cartes de « Mes stats », rangées pour remplir la place qu'on leur donne :
/// les bords s'alignent, en bas comme sur les côtés. Quand elles n'y tiennent
/// plus, la page défile.
class StatsBoard extends StatelessWidget {
  const StatsBoard({
    super.key,
    required this.controller,
    required this.device,
    required this.onShowAll,
    this.onRefresh,
  });

  final MyStatsController controller;
  final StatsDevice device;

  /// Ouvre la période « Depuis le début ».
  final VoidCallback onShowAll;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        // Dans une page qui défile déjà, la hauteur est libre : les cartes
        // prennent leur minimum.
        final bounded = constraints.hasBoundedHeight;
        final width = constraints.maxWidth;
        if (controller.table && device != StatsDevice.tv) {
          final table = StatsTable(
              controller: controller, wide: bounded && width >= 1000);
          return bounded && width < 1000
              ? SingleChildScrollView(child: table)
              : table;
        }
        final height = bounded ? constraints.maxHeight : 0.0;
        final scale = math.max(
            1.0,
            MediaQuery.textScalerOf(context).scale(AppType.body) /
                AppType.body);
        final layout = _Layout.of(device, width, height);
        final gap = device == StatsDevice.tv ? 10.0 : 12.0;
        final gaps = gap * (layout.rows.length - 1);
        final rows = fitRows(height - gaps, [
          for (final row in layout.rows) (min: row.min * scale, flex: row.flex),
        ]);
        final tops = [0.0];
        for (final row in rows) {
          tops.add(tops.last + row + gap);
        }
        final total = tops.last - gap;
        final column = (width + gap) / 12;
        final grid = SizedBox(
          width: width,
          height: total,
          child: Stack(children: [
            for (final MapEntry(key: card, value: place)
                in layout.places.entries)
              Positioned(
                key: ValueKey(card),
                left: place.left * column,
                top: tops[place.top],
                width: (place.right - place.left) * column - gap,
                height: tops[place.bottom] - tops[place.top] - gap,
                child: _card(card, layout, width),
              ),
          ]),
        );
        Widget content = grid;
        if (bounded) {
          content = SingleChildScrollView(
            physics: onRefresh == null
                ? null
                : const AlwaysScrollableScrollPhysics(),
            child: grid,
          );
          if (onRefresh case final refresh?) {
            content = RefreshIndicator(onRefresh: refresh, child: content);
          }
        }
        return Stack(
          // L'infobulle d'une carte du bord peut sortir de la grille.
          clipBehavior: Clip.none,
          children: [
            content,
            Positioned.fill(child: StatsTipLayer(controller: controller)),
          ],
        );
      });

  Widget _card(_Card card, _Layout layout, double width) {
    final touch = device == StatsDevice.touch;
    final phone = identical(layout, _Layout.phone);
    final rowHeight = touch ? 48.0 : (device == StatsDevice.tv ? 42.0 : 38.0);
    // Au doigt, une liste qui défile dans une page qui défile retient le geste.
    final scrolls = device == StatsDevice.desktop;
    return switch (card) {
      _Card.hero => StatsHeroCard(
          controller: controller,
          size: phone || device == StatsDevice.tv
              ? AppType.hero
              : AppType.countdownCompact,
          showDetails: !phone &&
              device != StatsDevice.tv &&
              (width >= 1080 || identical(layout, _Layout.tablet)),
        ),
      _Card.habits => StatsHabitsCard(controller: controller, dense: !touch),
      _Card.titles => StatsTitlesCard(
          controller: controller,
          dense: !touch,
          rowHeight: rowHeight,
          scrolls: scrolls,
        ),
      _Card.progress => StatsProgressCard(
          controller: controller,
          rowHeight: rowHeight,
          scrolls: scrolls,
        ),
      _Card.taste => StatsTasteCard(
          controller: controller,
          dense: !touch,
          rowHeight: rowHeight,
          scrolls: scrolls,
          onShowAll: onShowAll,
          withRecords: !layout.places.containsKey(_Card.records),
        ),
      _Card.records => StatsRecordsCard(
          controller: controller,
          onShowAll: onShowAll,
          rowHeight: rowHeight,
          scrolls: scrolls,
        ),
    };
  }
}
