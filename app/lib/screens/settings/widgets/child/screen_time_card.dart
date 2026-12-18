import 'package:material_ui/material_ui.dart';

import '../../../../l10n/locale_formats.dart';
import '../../../../l10n/tr.dart';
import '../../../../models/child_page.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_type.dart';
import '../../../../tv/nav/tv_focusable.dart';
import '../settings_ui.dart';
import 'screen_time_text.dart';

/// Où en est l'enfant aujourd'hui, et de quoi le laisser finir son film.
class ScreenTimeCard extends StatelessWidget {
  const ScreenTimeCard({
    super.key,
    required this.time,
    required this.onGive,
    this.now,
  });

  final ScreenTime time;

  /// Accorde ce nombre de minutes ; 0 reprend ce qui l'était. Null pendant un
  /// envoi.
  final ValueChanged<int>? onGive;

  /// L'heure d'ici, pour les tests.
  final DateTime? now;

  /// Les durées qui laissent vraiment plus de temps qu'il n'en reste : sur une
  /// heure restante, « encore 30 min » ne changerait rien.
  List<int> _helpful(DateTime reference) {
    final left = time.remaining;
    if (left == null) return const [];
    final given = time.freeUntil?.difference(reference) ?? Duration.zero;
    return [
      for (final minutes in const [30, 60, 120])
        if (given + Duration(minutes: minutes) > left) minutes,
    ].take(2).toList();
  }

  String get _headline {
    if (time.over case final over?) return screenTimeOverLabel(over);
    final left = time.remaining;
    return left == null
        ? tr('Sans limite aujourd’hui')
        : tr('Encore {0}', [formatWatchTime(left.inSeconds)]);
  }

  String? _detail(DateTime reference) {
    if (time.over != null) return screenTimeResumeLabel(time, now: reference);
    if (time.freeUntil case final until?) {
      return tr('Temps accordé jusqu’à {0}', [LocaleFormats.time(until)]);
    }
    return time.today.bedtime.isEmpty
        ? null
        : tr('Coucher à {0}', [time.today.bedtime]);
  }

  @override
  Widget build(BuildContext context) {
    final reference = now ?? DateTime.now();
    final detail = _detail(reference);
    final give = onGive;
    return SettingsGroup(
      icon: AppIcons.duration,
      title: tr('Temps d’écran'),
      padded: true,
      children: [
        Text(
          _headline,
          style: TextStyle(
            color:
                time.over == null ? AppColors.textPrimary : AppColors.warning,
            fontSize: AppType.title2,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        if (detail != null) ...[
          const SizedBox(height: 4),
          Text(
            detail,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.subhead,
            ),
          ),
        ],
        const SizedBox(height: 18),
        _WatchedMeter(
          label: tr('Aujourd’hui'),
          watched: time.watchedToday,
          limit: time.today.minutes,
        ),
        const SizedBox(height: 14),
        _WatchedMeter(
          label: tr('Cette semaine'),
          watched: time.watchedWeek,
          limit: time.rules.weekMinutes,
        ),
        if (time.remaining != null) ...[
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final minutes in _helpful(reference))
                _GiveButton(
                  label:
                      tr('Laisser encore {0}', [formatWatchTime(minutes * 60)]),
                  onPressed: give == null ? null : () => give(minutes),
                ),
              if (time.freeUntil != null)
                _GiveButton(
                  label: tr('Retirer le temps accordé'),
                  onPressed: give == null ? null : () => give(0),
                ),
            ],
          ),
        ],
        if (time.clockDiffers(reference)) ...[
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(AppIcons.warning, size: 16, color: AppColors.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(
                      'Le serveur croit qu’il est {0}, et c’est lui qui compte '
                      'les jours et l’heure du coucher. Son fuseau horaire '
                      '(TZ) est à régler.',
                      [time.serverTime]),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _GiveButton extends StatelessWidget {
  const _GiveButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TvFocusable(
        onSelect: onPressed,
        child: OutlinedButton(onPressed: onPressed, child: Text(label)),
      );
}

/// « Aujourd'hui, 48 min sur 1 h 30 », avec sa barre quand il y a une limite.
class _WatchedMeter extends StatelessWidget {
  const _WatchedMeter({
    required this.label,
    required this.watched,
    required this.limit,
  });

  final String label;
  final Duration watched;

  /// En minutes. Null : sans limite ; 0 : pas d'écran.
  final int? limit;

  static String _minutes(int minutes) =>
      minutes == 0 ? '0 min' : formatWatchTime(minutes * 60);

  @override
  Widget build(BuildContext context) {
    final limit = this.limit;
    final seen = _minutes(watched.inMinutes);
    final share = limit == null || limit == 0
        ? null
        : (watched.inSeconds / (limit * 60)).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              limit == null ? seen : tr('{0} sur {1}', [seen, _minutes(limit)]),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.subhead,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (share != null) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 5,
              color: share >= 1 ? AppColors.warning : AppColors.primary,
              backgroundColor: AppColors.surfaceHover,
              semanticsLabel: label,
              // Un nombre nu : l'arbre d'accessibilité refuse « 40 % ».
              semanticsValue: '${(share * 100).round()}',
            ),
          ),
        ],
      ],
    );
  }
}
