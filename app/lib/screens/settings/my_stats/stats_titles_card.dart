import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/poster_url.dart';
import '../../../widgets/global/app_network_image.dart';
import '../widgets/media_thumb.dart';
import '../widgets/settings_segmented.dart';
import '../widgets/settings_ui.dart' show SettingsEmptyNote, formatWatchTime;
import 'my_stats_controller.dart';
import 'stats_deck.dart';
import 'stats_geometry.dart';
import 'stats_names.dart';
import 'stats_parts.dart';
import 'stats_tally.dart';

/// Les titres de la période : une mosaïque où chaque case a la surface du temps
/// passé, ou un classement. Ses couleurs sont celles des autres graphiques :
/// elle leur sert de légende.
class StatsTitlesCard extends StatelessWidget {
  const StatsTitlesCard({
    super.key,
    required this.controller,
    required this.dense,
    required this.rowHeight,
    required this.scrolls,
  });

  final MyStatsController controller;
  final bool dense;
  final double rowHeight;
  final bool scrolls;

  @override
  Widget build(BuildContext context) => StatsCard(
        title: tr('Mes titres'),
        trailing: SettingsSegmented<bool>(
          dense: dense,
          value: controller.listView,
          options: [(false, tr('Mosaïque')), (true, tr('Classement'))],
          onChanged: controller.showList,
        ),
        child: controller.tally.slots.total == 0 && !controller.replaying
            ? Center(
                child:
                    SettingsEmptyNote(tr('Aucune lecture sur cette période.')))
            : controller.listView
                ? _Ranking(
                    controller: controller,
                    rowHeight: rowHeight,
                    scrolls: scrolls)
                : _Mosaic(controller: controller),
      );
}

/// Un titre survolé ou filtré ailleurs laisse les autres en retrait.
bool _dimmed(MyStatsController controller, int slot) {
  final slots = controller.tally.slots;
  final titles = controller.deck.titlesOf(slot);
  return (slots.base[slot] > 0 && slots.lit[slot] == 0) ||
      titles.every((t) => controller.pins.drops(StatsAxis.title, t));
}

bool _picked(MyStatsController controller, int slot) => controller.deck
    .titlesOf(slot)
    .every((t) => controller.pins.picks(StatsAxis.title, t));

Widget _target(MyStatsController controller, int slot,
    {required Widget child, double radius = 10}) {
  final deck = controller.deck;
  final titles = deck.titlesOf(slot);
  final name = slotName(deck, slot);
  return StatsTarget(
    key: ValueKey(slot),
    controller: controller,
    element: StatsFilter({StatsAxis.title: titles}),
    own: const [StatsAxis.title],
    name: name,
    label: tr('{0} · {1}', [
      name,
      formatStat(controller.metric, controller.tally.slots.base[slot]),
    ]),
    selected: _picked(controller, slot),
    radius: radius,
    onTap: () => controller.toggle(StatsAxis.title, titles),
    child: child,
  );
}

class _Mosaic extends StatelessWidget {
  const _Mosaic({required this.controller});
  final MyStatsController controller;

  static const double _gap = 4;

  /// Un titre à peine commencé garde une case qu'on peut viser.
  static const double _minShare = 0.012;

  List<Rect> _place(List<int> sizes, Size size) {
    final total = sizes.fold<int>(0, (s, v) => s + v);
    return mosaic(
      [
        for (final value in sizes)
          value == 0 ? 0 : math.max(value.toDouble(), total * _minShare),
      ],
      // Un écart de plus que la carte : celui du bord droit et du bas se perd.
      Offset.zero & Size(size.width + _gap, size.height + _gap),
    );
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final slots = controller.tally.slots;
        final count = controller.deck.slotCount;
        // Pendant « Rejouer », les cases gardent leur place et se remplissent.
        final sizes =
            controller.replaying ? controller.tally.fullSlots : slots.base;
        final tiles = _place(sizes, constraints.biggest);
        return StatsGlide(
          cascade: count,
          origin: [
            for (final side in [0, 1, 2, 3, 4])
              for (final tile in tiles)
                switch (side) {
                  0 => tile.center.dx,
                  1 => tile.center.dy,
                  4 => 1,
                  _ => 0,
                },
          ],
          values: [
            for (final tile in tiles) tile.left,
            for (final tile in tiles) tile.top,
            for (final tile in tiles) math.max(0, tile.width - _gap),
            for (final tile in tiles) math.max(0, tile.height - _gap),
            for (var s = 0; s < count; s++)
              sizes[s] == 0 ? 0 : slots.base[s] / sizes[s],
          ],
          builder: (context, values) => Stack(
            clipBehavior: Clip.none,
            children: [
              for (var s = 0; s < count; s++)
                if (values[2 * count + s] > 2 && values[3 * count + s] > 2)
                  Positioned(
                    key: ValueKey(s),
                    left: values[s],
                    top: values[count + s],
                    width: values[2 * count + s],
                    height: values[3 * count + s],
                    child: _target(
                      controller,
                      s,
                      child: _Tile(
                        controller: controller,
                        slot: s,
                        size: Size(math.max(0, tiles[s].width - _gap),
                            math.max(0, tiles[s].height - _gap)),
                        fill: values[4 * count + s],
                      ),
                    ),
                  ),
            ],
          ),
        );
      });
}

/// Une case : son affiche, son nom et son temps, autant que la place le permet.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.controller,
    required this.slot,
    required this.size,
    required this.fill,
  });

  final MyStatsController controller;
  final int slot;

  /// La taille d'arrivée : le texte s'y cale une fois, au lieu de se recouper à
  /// chaque image du mouvement.
  final Size size;

  /// De 0 à 1 : la part déjà jouée pendant « Rejouer ».
  final double fill;

  static const List<double> _nameSizes = [
    AppType.title2,
    AppType.title3,
    AppType.headline,
    AppType.callout,
    AppType.body,
    AppType.subhead,
    AppType.footnote,
  ];

  /// La plus grande taille où le nom tient, en trois lignes au plus et sans
  /// couper un mot.
  static (TextStyle, double) _fit(BuildContext context, String name,
      double width, double height, double wanted) {
    final base = DefaultTextStyle.of(context).style.copyWith(
        fontWeight: FontWeight.w700, letterSpacing: -0.1, height: 1.18);
    final scaler = MediaQuery.textScalerOf(context);
    final longest =
        name.split(' ').reduce((a, b) => a.length >= b.length ? a : b);
    double measure(String text, TextStyle style, {int? lines}) {
      final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: lines)
        ..layout(maxWidth: lines == null ? double.infinity : width);
      final out = lines == null
          ? painter.width
          : (painter.didExceedMaxLines ? double.infinity : painter.height);
      painter.dispose();
      return out;
    }

    for (final fontSize in _nameSizes) {
      if (fontSize > wanted && fontSize != _nameSizes.last) continue;
      final style = base.copyWith(fontSize: fontSize);
      final tall = measure(name, style, lines: 3);
      if (measure(longest, style) <= width && tall <= height) {
        return (style, tall);
      }
    }
    final style = base.copyWith(fontSize: _nameSizes.last);
    return (style, 0);
  }

  @override
  Widget build(BuildContext context) {
    final deck = controller.deck, tally = controller.tally;
    final name = slotName(deck, slot);
    final picked = _picked(controller, slot);
    final hovered = controller.light != null;
    final base = tally.slots.base[slot], lit = tally.slots.lit[slot];
    final color = slotTileColor(deck, slot);

    // Un filtre croisé au survol : la case s'éteint à mesure que sa part baisse.
    final opacity =
        hovered && controller.light![StatsAxis.title] == null && lit > 0
            ? 0.5 + 0.5 * math.sqrt(lit / base)
            : _dimmed(controller, slot)
                ? kStatsDimmed
                : 1.0;

    final width = size.width - 18, height = size.height - 18;
    final wanted = math.sqrt(size.width * size.height) / 10;
    final showsName = size.width > 44 &&
        height > MediaQuery.textScalerOf(context).scale(AppType.footnote) * 1.2;
    final (style, nameHeight) = showsName
        ? _fit(context, name, width, height, wanted)
        : (const TextStyle(), 0.0);
    final scaler = MediaQuery.textScalerOf(context);
    final valueLine = scaler.scale(AppType.footnote) * 1.5;
    final detailLine = scaler.scale(AppType.footnote) * 1.3;
    final textHeight = !showsName
        ? 0.0
        : nameHeight == 0
            ? scaler.scale(AppType.footnote) * 1.2
            : nameHeight;
    final showsValue = height - textHeight > valueLine && size.width > 58;
    final showsDetail =
        height - textHeight > valueLine + detailLine + 14 && size.width > 110;
    final below = textHeight +
        (showsValue ? valueLine : 0) +
        (showsDetail ? detailLine : 0);

    final poster = deck.isOthers(slot)
        ? null
        : cardPosterUrl(deck.titles[deck.ranked[slot]].posterUrl,
            serverBaseUrl: context.read<ApiClient>().baseUrl);
    final posterHeight =
        math.min(math.min(200.0, height - below - 8), (width - 4) * 1.5);
    final showsPoster =
        poster != null && poster.isNotEmpty && posterHeight > 30;

    return AnimatedOpacity(
      duration: AppMotion.fade(context),
      opacity: opacity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              color,
              color,
              AppColors.surfaceElevated,
              AppColors.surfaceElevated
            ],
            stops: [0, fill.clamp(0, 1), fill.clamp(0, 1), 1],
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: size.width,
            maxWidth: size.width,
            minHeight: size.height,
            maxHeight: size.height,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: picked
                      ? AppColors.focus
                      : Colors.white.withValues(alpha: 0.07),
                  width: picked ? 2 : 1,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(9, 10, 7, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showsPoster)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: AppNetworkImage(
                          url: poster,
                          width: posterHeight / 1.5,
                          height: posterHeight,
                          fit: BoxFit.cover,
                          errorWidget: const SizedBox.shrink(),
                        ),
                      ),
                    const Spacer(),
                    if (showsName)
                      Text(name,
                          maxLines: nameHeight == 0 ? 1 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: style),
                    if (showsValue)
                      Text(
                          formatStat(controller.metric,
                              hovered && lit > 0 ? lit : base),
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                              fontSize: AppType.footnote,
                              height: 1.5,
                              fontWeight: FontWeight.w600)),
                    if (showsDetail)
                      Text(
                          controller.metric == StatsMetric.time
                              ? trPlural(tally.slotPlays[slot], '{0} lecture',
                                  '{0} lectures')
                              : formatWatchTime(tally.slotSeconds[slot]),
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: AppType.footnote,
                              height: 1.3)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ranking extends StatelessWidget {
  const _Ranking({
    required this.controller,
    required this.rowHeight,
    required this.scrolls,
  });
  final bool scrolls;
  final MyStatsController controller;
  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    final deck = controller.deck, slots = controller.tally.slots;
    final top = math.max(1, slots.max);
    final order = [
      for (var s = 0; s < deck.slotCount; s++)
        if (slots.base[s] > 0) s,
    ]..sort((a, b) => deck.isOthers(a) != deck.isOthers(b)
        ? (deck.isOthers(a) ? 1 : -1)
        : slots.base[b].compareTo(slots.base[a]));
    return StatsRows(
      minHeight: rowHeight,
      scrolls: scrolls,
      children: [
        for (final s in order)
          _target(
            controller,
            s,
            child: StatsRowFrame(
              selected: _picked(controller, s),
              dimmed: _dimmed(controller, s),
              child: Row(children: [
                MediaThumb(
                  posterUrl: deck.isOthers(s)
                      ? ''
                      : deck.titles[deck.ranked[s]].posterUrl,
                  width: 20,
                  isShow:
                      !deck.isOthers(s) && !deck.titles[deck.ranked[s]].isMovie,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatsLine(
                    name: slotName(deck, s),
                    value: formatStat(controller.metric, slots.base[s]),
                    share: slots.lit[s] / top,
                    ghost: slots.base[s] / top,
                    color: slotColor(deck, s),
                  ),
                ),
              ]),
            ),
          ),
      ],
    );
  }
}
