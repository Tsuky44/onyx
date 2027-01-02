import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import 'my_stats_controller.dart';
import 'stats_names.dart';
import 'stats_tally.dart';

/// L'infobulle : ce que pèse l'élément visé, à côté de la souris.
class StatsTipLayer extends StatefulWidget {
  const StatsTipLayer({super.key, required this.controller});
  final MyStatsController controller;

  @override
  State<StatsTipLayer> createState() => _StatsTipLayerState();
}

class _StatsTipLayerState extends State<StatsTipLayer> {
  static const double _width = 212;

  /// Mesuré quand la souris bouge, pas en construisant : la page se construit
  /// pendant une mise en page, où la taille d'une boîte ne se lit pas.
  ({StatsPointer pointer, Offset at, Size size})? _tip;

  @override
  void initState() {
    super.initState();
    widget.controller.pointer.addListener(_follow);
  }

  @override
  void didUpdateWidget(StatsTipLayer old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.pointer.removeListener(_follow);
    widget.controller.pointer.addListener(_follow);
  }

  @override
  void dispose() {
    widget.controller.pointer.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final pointer = widget.controller.pointer.value;
    final box = context.findRenderObject();
    setState(() => _tip = pointer == null || box is! RenderBox || !box.hasSize
        ? null
        : (
            pointer: pointer,
            at: box.globalToLocal(pointer.at),
            size: box.size,
          ));
  }

  @override
  Widget build(BuildContext context) {
    final tip = _tip;
    if (tip == null) return const SizedBox.expand();
    final (:pointer, :at, :size) = tip;
    final left =
        at.dx > size.width - _width - 28 ? at.dx - _width - 14 : at.dx + 14;
    final above = at.dy > 170;
    return IgnorePointer(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: left.clamp(4, math.max(4, size.width - _width - 4)),
            top: above ? null : at.dy + 14,
            bottom: above ? size.height - at.dy + 10 : null,
            width: _width,
            child: _Tip(controller: widget.controller, pointer: pointer),
          ),
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.controller, required this.pointer});
  final MyStatsController controller;
  final StatsPointer pointer;

  @override
  Widget build(BuildContext context) {
    final facts = pointer.facts;
    final top = facts.topTitle;
    final rows = [
      controller.metric == StatsMetric.time
          ? (tr('Lectures'), formatStat(StatsMetric.plays, facts.plays))
          : (tr('Temps'), formatStat(StatsMetric.time, facts.seconds)),
      (tr('Part'), formatShare(facts.value, facts.total)),
      if (top != null && !pointer.titled)
        (
          facts.titleCount > 1 ? tr('Surtout') : tr('Titre'),
          controller.deck.titles[top].title
        ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surfaceHover,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.glassBorder),
        boxShadow: const [
          BoxShadow(
              color: AppColors.watchedVeil,
              blurRadius: 24,
              offset: Offset(0, 8)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(pointer.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w600)),
            Text(formatStat(controller.metric, facts.value),
                style: const TextStyle(
                    fontSize: AppType.title3, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            for (final (key, value) in rows)
              Row(children: [
                Text(key,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(value,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: AppType.footnote,
                          fontWeight: FontWeight.w600)),
                ),
              ]),
          ],
        ),
      ),
    );
  }
}
