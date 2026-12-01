import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import 'calendar_shared.dart';

/// Case d'une journée de la vue Mois : numéro du jour, point vert quand une
/// sortie est déjà sur le serveur, affiches des œuvres en éventail et titre
/// de la première. Le détail se lit dans le panneau du jour
/// (`MonthDayPanel`) : la souris qui s'arrête sur une case le remplit, et un
/// clic (ou un toucher) aussi.
class MonthDayCell extends StatefulWidget {
  const MonthDayCell({
    super.key,
    required this.day,
    required this.isOutsideMonth,
    required this.isToday,
    required this.isSelected,
    required this.entries,
    required this.onTap,
    this.onHoverSelect,
  });

  final DateTime day;
  final bool isOutsideMonth;
  final bool isToday;
  final bool isSelected;
  final List<CalendarEntry> entries;

  /// Sélectionne le jour au clic ou au toucher.
  final VoidCallback onTap;

  /// Sélectionne le jour quand la souris reste sur la case, ou null pour ne
  /// rien faire au survol (jours du mois voisin, voir `CalendarMonthView`).
  final VoidCallback? onHoverSelect;

  /// Temps que la souris doit rester sur une case pour la sélectionner. Sans
  /// ce délai, aller de la grille au panneau sélectionnait chaque jour
  /// traversé en route, et le panneau montrait le dernier, pas celui visé.
  static const Duration hoverSelectDelay = AppMotion.micro;

  @override
  State<MonthDayCell> createState() => _MonthDayCellState();
}

class _MonthDayCellState extends State<MonthDayCell> {
  bool _hovered = false;
  Timer? _hoverSelect;

  @override
  void dispose() {
    _hoverSelect?.cancel();
    super.dispose();
  }

  void _setHover(PointerEvent event, bool hovered) {
    if (event.kind == PointerDeviceKind.touch || _hovered == hovered) return;
    _hoverSelect?.cancel();
    if (hovered && !widget.isSelected && widget.onHoverSelect != null) {
      _hoverSelect = Timer(MonthDayCell.hoverSelectDelay, () {
        if (mounted && _hovered) widget.onHoverSelect?.call();
      });
    }
    setState(() => _hovered = hovered);
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final groups = groupCalendarEntriesByShow(entries);
    final hasReleases = groups.isNotEmpty;
    final hasReady = entries.any((e) => e.ready);
    final selected = widget.isSelected;

    // Une journée sans sortie reste transparente pour que l'œil aille aux
    // jours qui en ont ; la sélection, elle, se voit partout.
    final Color background;
    if (selected) {
      background = AppColors.surfaceHover;
    } else if (_hovered) {
      background = hasReleases ? AppColors.surfaceElevated : AppColors.glassFill;
    } else {
      background = hasReleases ? AppColors.surface : Colors.transparent;
    }

    // Un seul contour fort à l'écran, celui de la sélection ; aujourd'hui
    // garde un liseré d'accent quand il n'est pas sélectionné.
    final Border border;
    if (selected) {
      border = Border.all(color: AppColors.focus.withValues(alpha: 0.9), width: 1.5);
    } else if (widget.isToday) {
      border = Border.all(color: AppColors.accent.withValues(alpha: 0.65), width: 1.5);
    } else {
      border = Border.all(
        color: Colors.white.withValues(alpha: hasReleases ? 0.07 : 0.04),
      );
    }

    final semantic = !hasReleases
        ? tr('{0}, rien de prévu', [
            CalendarFormat.dayHeader(widget.day, widget.day),
          ])
        : tr('{0}, {1}', [
            CalendarFormat.dayHeader(widget.day, widget.day),
            trPlural(entries.length, '{0} sortie', '{0} sorties'),
          ]);

    return Semantics(
      button: true,
      selected: selected,
      label: semantic,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (event) => _setHover(event, true),
        onExit: (event) => _setHover(event, false),
        child: Opacity(
          opacity: widget.isOutsideMonth ? 0.5 : 1,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(12),
            hoverColor: Colors.transparent,
            child: AnimatedContainer(
              duration: AppMotion.fade(context, AppMotion.micro),
              curve: AppMotion.curve,
              padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(12),
                border: border,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final posterWidth = _CellReleases.posterWidthFor(
                    constraints.biggest,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SizedBox(
                        height: 22,
                        child: Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: _MonthDayNumber(
                                  day: widget.day,
                                  isToday: widget.isToday,
                                  hasReleases: hasReleases,
                                ),
                              ),
                            ),
                            if (hasReady) const _ReadyDot(),
                          ],
                        ),
                      ),
                      if (hasReleases)
                        _CellReleases(groups: groups, posterWidth: posterWidth),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Affiches en éventail (trois au plus) et titre de la première œuvre,
/// suivi de « +N » pour les autres ou du nombre d'épisodes d'une saison
/// sortie d'un coup.
class _CellReleases extends StatelessWidget {
  const _CellReleases({required this.groups, required this.posterWidth});

  final List<List<CalendarEntry>> groups;

  /// Largeur des affiches, ou null quand elles ne tiennent pas.
  final double? posterWidth;

  /// Hauteur prise par l'en-tête de la case, le titre et les écarts.
  static const double _reserved = 22 + 5 + 16;
  static const double _minPosterWidth = 24;
  static const double _maxPosterWidth = 60;

  /// Part de chaque affiche recouverte par la suivante.
  static const double _overlapRatio = 0.35;

  /// Les affiches prennent la place que la case leur laisse : à 24 px fixes,
  /// elles restaient minuscules dans les grandes cases d'un écran de bureau.
  /// En dessous de 24 px (fenêtre basse), le titre seul reste.
  static double? posterWidthFor(Size content) {
    final byHeight = (content.height - _reserved) / 1.5;
    // Trois affiches en éventail doivent tenir dans la largeur de la case.
    final byWidth = content.width / (3 - 2 * _overlapRatio);
    final width =
        [byHeight, byWidth, _maxPosterWidth].reduce((a, b) => a < b ? a : b);
    return width < _minPosterWidth ? null : width.floorToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final first = groups.first;
    final shown = groups.take(3).toList(growable: false);
    final String extra;
    if (groups.length > 1) {
      extra = tr('+{0}', [groups.length - 1]);
    } else if (first.length > 1) {
      extra = tr('{0} ép.', [first.length]);
    } else {
      extra = '';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (posterWidth case final pw?) ...[
          SizedBox(
            height: pw * 1.5,
            width: pw + (shown.length - 1) * pw * (1 - _overlapRatio),
            child: Stack(
              children: [
                // La première œuvre passe au-dessus : on peint à l'envers.
                for (var i = shown.length - 1; i >= 0; i--)
                  Positioned(
                    left: i * pw * (1 - _overlapRatio),
                    top: 0,
                    width: pw,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: AppColors.surface, width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: CalendarPoster(
                        title: shown[i].first.title,
                        hue: shown[i].first.hue,
                        posterUrl: shown[i].first.posterUrl,
                        borderRadius: 4,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 5),
        ],
        Row(
          children: [
            Flexible(
              child: Text(
                first.first.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (extra.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(
                extra,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _ReadyDot extends StatelessWidget {
  const _ReadyDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: AppColors.success,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: AppColors.success.withValues(alpha: 0.25),
            spreadRadius: 3,
          ),
        ],
      ),
    );
  }
}

/// Numéro du jour : pastille d'accent pour aujourd'hui, et mois abrégé sur
/// le 1er (« 1 déc. ») pour que les jours du mois voisin se lisent comme tels.
class _MonthDayNumber extends StatelessWidget {
  const _MonthDayNumber({
    required this.day,
    required this.isToday,
    required this.hasReleases,
  });

  final DateTime day;
  final bool isToday;
  final bool hasReleases;

  @override
  Widget build(BuildContext context) {
    final label = day.day == 1
        ? tr('{0} {1}', [day.day, CalendarFormat.monthShort(day.month)])
        : '${day.day}';
    if (isToday) {
      // Sans `alignment` : un Container aligné prend toute la largeur offerte
      // et la pastille barrait la case entière.
      return DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 10),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w800,
                height: 1.1,
                color: AppColors.onAccent,
              ),
            ),
          ),
        ),
      );
    }
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: AppType.subhead,
        fontWeight: FontWeight.w800,
        height: 1.1,
        color: hasReleases ? AppColors.textPrimary : AppColors.textMuted,
      ),
    );
  }
}
