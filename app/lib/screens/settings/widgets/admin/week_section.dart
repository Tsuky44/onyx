import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../l10n/locale_formats.dart';
import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';
import '../../../../theme/app_type.dart';
import '../media_thumb.dart';
import '../settings_ui.dart';
import '../stats_charts.dart';

/// « Les 7 derniers jours » : le temps regardé chaque jour, et les titres
/// qu'on a le plus regardés.
class WeekSection extends StatelessWidget {
  const WeekSection(this.week, {super.key, this.onOpenStats});

  final PlaybackStats week;
  final VoidCallback? onOpenStats;

  /// Sous cette largeur, les titres passent sous les barres.
  static const double _wideFrom = 620;

  static const int _tops = 3;

  @override
  Widget build(BuildContext context) {
    final top = week.topMedia.take(_tops).toList();
    return SettingsGroup(
      title: tr('Les 7 derniers jours'),
      trailing: onOpenStats == null
          ? null
          : TextButton(
              onPressed: onOpenStats,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: Text(tr('Statistiques')),
            ),
      children: [
        if (week.plays == 0)
          SettingsEmptyNote(tr('Aucune lecture ces sept derniers jours.'))
        else
          LayoutBuilder(builder: (context, constraints) {
            final days = Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
              child: _Days(week),
            );
            final titles = _TopTitles(top);
            if (constraints.maxWidth < _wideFrom) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [days, titles],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: days),
                const SizedBox(width: 12),
                Expanded(flex: 3, child: titles),
              ],
            );
          }),
      ],
    );
  }
}

class _Days extends StatelessWidget {
  const _Days(this.week);

  final PlaybackStats week;

  static const double _height = 104;

  @override
  Widget build(BuildContext context) {
    final most =
        week.daily.fold<int>(1, (a, day) => math.max(a, day.watchedSeconds));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: formatWatchTime(week.watchedSeconds),
            style: const TextStyle(
              fontSize: AppType.title1,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
            ),
            children: [
              TextSpan(
                text: '  ${[
                  trPlural(week.plays, '{0} lecture', '{0} lectures'),
                  trPlural(week.activeUsers, '{0} personne', '{0} personnes'),
                ].join(' · ')}',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, day) in week.daily.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _Day(
                  day,
                  share: day.watchedSeconds / most,
                  today: i == week.daily.length - 1,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _Day extends StatelessWidget {
  const _Day(this.day, {required this.share, required this.today});

  final DailyStat day;
  final double share;
  final bool today;

  @override
  Widget build(BuildContext context) {
    const quiet = TextStyle(
      color: AppColors.textSecondary,
      fontSize: AppType.caption,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Semantics(
      container: true,
      label: tr('{0} · {1}',
          [formatDay(day.date), formatWatchTime(day.watchedSeconds)]),
      child: ExcludeSemantics(
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                day.watchedSeconds < 60
                    ? ''
                    : formatWatchTime(day.watchedSeconds),
                style: quiet,
              ),
            ),
            const SizedBox(height: 5),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: share),
              duration: AppMotion.move(context, AppMotion.unfold),
              curve: AppMotion.curve,
              builder: (_, value, __) => Container(
                height: math.max(3, _Days._height * value),
                constraints: const BoxConstraints(maxWidth: 64),
                decoration: BoxDecoration(
                  color: today
                      ? AppColors.progress
                      : AppColors.textPrimary.withValues(alpha: 0.2),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(6),
                    bottom: Radius.circular(2),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              today ? tr('auj.') : LocaleFormats.shortWeekday(day.date),
              maxLines: 1,
              style: today
                  ? quiet.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    )
                  : quiet,
            ),
          ],
        ),
      ),
    );
  }
}

class _TopTitles extends StatelessWidget {
  const _TopTitles(this.top);

  final List<StatBucket> top;

  @override
  Widget build(BuildContext context) {
    if (top.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          child: Text(
            tr('Les plus regardés'),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        for (final media in top)
          StatBarRow(
            leading: MediaThumb(
              posterUrl: media.posterUrl,
              width: 34,
              isShow: media.mediaType == 'show',
            ),
            label: media.label,
            detail: trPlural(media.plays, '{0} lecture', '{0} lectures'),
            value: media.watchedSeconds,
            max: top.first.watchedSeconds,
          ),
      ],
    );
  }
}
