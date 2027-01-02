import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/responsive.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../theme/focus_fill.dart';
import '../../../tv/tv_focus.dart';
import '../../../tv/tv_mode.dart';
import '../../retro/retro_screen.dart';
import '../widgets/my_stats/my_stats_titles.dart' show openStatsTitle;
import '../widgets/settings_page.dart' show SettingsLayout;
import '../widgets/settings_segmented.dart';
import '../widgets/settings_ui.dart' show formatDay, formatWatchTime;
import 'my_stats_controller.dart';
import 'stats_deck.dart';
import 'stats_highlights.dart';
import 'stats_names.dart';
import 'stats_tally.dart';

/// Les commandes de toute la page : revoir sa Rétro, « Rejouer », la mesure,
/// la période, les tableaux.
class StatsToolbar extends StatelessWidget {
  const StatsToolbar({
    super.key,
    required this.controller,
    required this.periods,
    required this.retroYear,
  });

  final MyStatsController controller;
  final Widget periods;
  final int? retroYear;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: SettingsLayout.maybeOf(context)?.isWide ?? false
              ? WrapAlignment.end
              : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (retroYear case final year?)
              StatsPill(
                icon: Icons.auto_awesome_rounded,
                label: tr('Rétro {0}', [year]),
                onTap: () => RetroScreen.open(context, year),
              ),
            StatsPill(
              icon: controller.replaying
                  ? Icons.stop_rounded
                  : Icons.play_arrow_rounded,
              label: controller.replaying ? tr('Arrêter') : tr('Rejouer'),
              onTap: controller.toggleReplay,
            ),
            SettingsSegmented<StatsMetric>(
              value: controller.metric,
              options: [
                (StatsMetric.time, tr('Temps')),
                (StatsMetric.plays, tr('Lectures')),
              ],
              onChanged: controller.count,
            ),
            periods,
            // De loin et à la télécommande, des tableaux ne se lisent pas.
            if (!TvScope.of(context))
              StatsPill(
                icon: controller.table
                    ? Icons.dashboard_rounded
                    : Icons.table_rows_rounded,
                tooltip: controller.table
                    ? tr('Voir les graphiques')
                    : tr('Voir les tableaux'),
                onTap: controller.toggleTable,
              ),
          ],
        ),
      );
}

/// Une petite commande : un bouton, ou un filtre posé qu'on retire.
class StatsPill extends StatefulWidget {
  const StatsPill({
    super.key,
    required this.onTap,
    this.icon,
    this.label,
    this.tooltip,
    this.removes = false,
    this.dense = false,
  }) : assert(label != null || tooltip != null);

  final VoidCallback onTap;
  final IconData? icon;
  final String? label;
  final String? tooltip;

  /// Un filtre posé : blanc, avec une croix.
  final bool removes;

  /// Dans la ligne des filtres, pour qu'elle garde sa hauteur.
  final bool dense;

  @override
  State<StatsPill> createState() => _StatsPillState();
}

class _StatsPillState extends State<StatsPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tv = TvScope.of(context);
    final label = widget.label;
    // Sur un téléviseur, le blanc est au focus (ADR-0112).
    final white = tv ? _focused : widget.removes;
    final ink = white ? FocusFill.ink : AppColors.textPrimary;
    final height = widget.removes || widget.dense ? 32.0 : 38.0;
    final touch = SettingsLayout.isHandheld(context);
    final pill = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        label: widget.tooltip ?? label,
        onTap: widget.onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: TvFocusable(
            onSelect: widget.onTap,
            focusScale: 1,
            showRing: !tv,
            borderRadius: BorderRadius.circular(10),
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: AnimatedContainer(
              duration: AppMotion.fade(context, AppMotion.micro),
              constraints: BoxConstraints(
                  minHeight: touch ? AppLayout.minTouchTarget(context) : height,
                  minWidth: height),
              padding: EdgeInsets.symmetric(horizontal: label == null ? 9 : 12),
              decoration: BoxDecoration(
                color: white
                    ? FocusFill.fill
                    : Colors.white.withValues(
                        alpha:
                            _hovered ? 0.12 : (widget.removes ? 0.16 : 0.06)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon case final icon?) ...[
                    Icon(icon, size: 18, color: ink),
                    if (label != null) const SizedBox(width: 6),
                  ],
                  if (label != null)
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: ink,
                                fontSize: AppType.subhead,
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                  if (widget.removes) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.close_rounded, size: 15, color: ink),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    return tooltip == null
        ? pill
        : Tooltip(message: tooltip, excludeFromSemantics: true, child: pill);
  }
}

/// La ligne sous l'en-tête : une phrase sur la période, ou les filtres posés.
/// Sa hauteur ne change pas, pour que les cartes ne bougent pas au premier
/// filtre.
class StatsHeadline extends StatelessWidget {
  const StatsHeadline({super.key, required this.controller, this.busy = false});

  final MyStatsController controller;

  /// Une autre période est en route.
  final bool busy;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(children: [
            Expanded(child: _content(context)),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(left: 12),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
          ]),
        ),
      );

  Widget _content(BuildContext context) {
    final deck = controller.deck, pins = controller.pins;
    if (controller.replayBin case final bin?) {
      return _phrase(tr('Lecture de la période : {0}', [binName(deck, bin)]));
    }
    if (pins.isEmpty) {
      return _phrase(_story());
    }
    final only = pins[StatsAxis.title];
    final title = only?.length == 1 ? deck.titles[only!.first] : null;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (name, remove) in _chips())
          StatsPill(
            label: name,
            tooltip: tr('Retirer le filtre {0}', [name]),
            removes: true,
            onTap: remove,
          ),
        if (title != null && title.id != null)
          StatsPill(
            icon: Icons.open_in_new_rounded,
            label: tr('Ouvrir la fiche'),
            dense: true,
            onTap: () => openStatsTitle(context,
                id: title.id!,
                isMovie: title.isMovie,
                title: title.title,
                posterUrl: title.posterUrl),
          ),
        StatsPill(
            label: tr('Tout effacer'), dense: true, onTap: controller.clear),
      ],
    );
  }

  Widget _phrase(String text) => Align(
        alignment: Alignment.centerLeft,
        child: Text(text,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.subhead)),
      );

  String _story() {
    final deck = controller.deck;
    final record = controller.highlights.recordDay;
    if (record == null) return tr('Aucune lecture sur cette période.');
    final next = nearlyFinished(deck);
    return [
      tr('Votre record : {0} de lecture le {1}.', [
        formatWatchTime(record.seconds),
        formatDay(deck.dateOf(record.day)),
      ]),
      if (next != null)
        trPlural(
          next.remaining,
          'Plus qu’un épisode pour finir {1}.',
          'Plus que {0} épisodes pour finir {1}.',
          [deck.titles[next.title].title],
        ),
    ].join(' ');
  }

  /// Une puce par titre, genre, appareil ou décennie ; une seule pour les
  /// jours, et une pour les heures.
  List<(String, VoidCallback)> _chips() {
    final deck = controller.deck, pins = controller.pins;
    final chips = <(String, VoidCallback)>[];
    for (final axis in pins.axes) {
      final values = pins[axis]!;
      void drop() => controller.drop([axis]);
      switch (axis) {
        case StatsAxis.day:
          chips.add((daysName(deck, values), drop));
        case StatsAxis.hour:
          chips.add((hoursName(values), drop));
        case StatsAxis.title:
          final others = deck.hasOthers
              ? deck.titlesOf(deck.slotCount - 1)
              : const <int>{};
          // Le groupe entier ne fait qu'une puce.
          final grouped = others.isNotEmpty && values.containsAll(others);
          for (final value in values) {
            if (grouped && others.contains(value)) continue;
            chips.add((
              valueName(deck, axis, value),
              () => controller.toggle(axis, {value})
            ));
          }
          if (grouped) {
            chips.add(
                (tr('Autres titres'), () => controller.toggle(axis, others)));
          }
        case StatsAxis.genre ||
              StatsAxis.device ||
              StatsAxis.decade ||
              StatsAxis.weekday:
          for (final value in values) {
            chips.add((
              valueName(deck, axis, value),
              () => controller.toggle(axis, {value})
            ));
          }
      }
    }
    return chips;
  }
}
