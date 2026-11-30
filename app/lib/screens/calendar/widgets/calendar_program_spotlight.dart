import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../providers/calendar_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/poster_url.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/app_network_image.dart';
import '../calendar_entry_launch.dart';
import 'calendar_poster_ambient.dart';
import 'calendar_shared.dart';

/// Bandeau 16:9 mettant en avant la prochaine sortie dans la vue Programme.
class ProgramSpotlight extends StatelessWidget {
  const ProgramSpotlight({
    super.key,
    required this.entry,
    required this.today,
  });

  final CalendarEntry entry;
  final DateTime today;

  String _spotlightSubtitle() {
    if (entry.kind == CalendarEntryKind.movie) return entry.subtitle;
    final badge = entry.badgeLabel;
    if (badge == null) return entry.programSubtitle;
    return '${entry.programSubtitle} · ${badge.toLowerCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final base = Provider.of<CalendarProvider?>(context, listen: false)
        ?.apiClient
        .baseUrl;
    final rawImage = entry.landscapeImageUrl;
    final resolved = rawImage != null
        ? resolvePosterUrl(rawImage, serverBaseUrl: base)
        : null;
    final heroUrl = resolved != null ? tmdbSizedUrl(resolved, 'w1280') : null;
    final fallbackPosterUrl = heroUrl == null && entry.posterUrl != null
        ? resolvePosterUrl(entry.posterUrl, serverBaseUrl: base)
        : null;
    final daysLeft = entry.date.difference(today).inDays;
    final countdown = daysLeft <= 0 ? tr('Jour J') : tr('J-{0}', [daysLeft]);
    final canRewatchSeason = entry.kind == CalendarEntryKind.show &&
        entry.mediaId != null &&
        (entry.seasonNumber ?? 0) > 1;
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.medium;
    final colors = calendarHueGradient(entry.hue);

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        constraints: const BoxConstraints(minHeight: 236),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.glassBorder),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
            stops: const [0.0, 0.7, 1.0],
          ),
        ),
        child: Stack(
          children: [
            if (heroUrl != null)
              Positioned.fill(
                child: AppNetworkImage(
                  url: heroUrl,
                  fit: BoxFit.cover,
                  decodeWidth: MediaQuery.sizeOf(context).width,
                  placeholder: const SizedBox.shrink(),
                  errorWidget: const SizedBox.shrink(),
                ),
              )
            else if (fallbackPosterUrl != null)
              Positioned.fill(
                child: CalendarPosterAmbient(
                  url: fallbackPosterUrl,
                  sigma: 40,
                  veil: 0.3,
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      AppColors.background.withValues(alpha: 0.96),
                      AppColors.background.withValues(alpha: 0.82),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.36, 0.74],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      AppColors.background.withValues(alpha: 0.72),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 22 : 30,
                compact ? 22 : 26,
                compact ? 22 : 30,
                compact ? 20 : 24,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text.rich(
                          TextSpan(
                            style: const TextStyle(
                              fontSize: AppType.caption,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.4,
                            ),
                            children: [
                              TextSpan(
                                text:
                                    '${tr('Prochaine sortie').toUpperCase()} · ',
                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              TextSpan(
                                text: (entry.ready
                                        ? tr('Disponible')
                                        : CalendarFormat.whyLabel(entry.source))
                                    .toUpperCase(),
                                style: TextStyle(
                                  color: entry.ready
                                      ? AppColors.success
                                      : AppColors.accentMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          entry.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? AppType.display : AppType.hero,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            height: 1.02,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _spotlightSubtitle(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppType.body,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            if (entry.ready) ...[
                              _SpotlightButton(
                                icon: AppIcons.play,
                                label: tr('Lecture'),
                                primary: true,
                                onPressed: () =>
                                    playCalendarEntry(context, entry),
                              ),
                              _SpotlightButton(
                                icon: AppIcons.info,
                                label: tr('Voir la fiche'),
                                primary: false,
                                onPressed: () =>
                                    openCalendarEntry(context, entry),
                              ),
                            ] else ...[
                              _SpotlightButton(
                                icon: AppIcons.info,
                                label: tr('Voir la fiche'),
                                primary: true,
                                onPressed: () =>
                                    openCalendarEntry(context, entry),
                              ),
                              if (canRewatchSeason)
                                _SpotlightButton(
                                  icon: AppIcons.play,
                                  label: tr(
                                    'Revoir la saison {0}',
                                    [entry.seasonNumber! - 1],
                                  ),
                                  primary: false,
                                  onPressed: () =>
                                      openCalendarRewatchSeason(context, entry),
                                ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  if (!compact && fallbackPosterUrl != null) ...[
                    SizedBox(
                      height: 152,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: AspectRatio(
                            aspectRatio: 2 / 3,
                            child: AppNetworkImage(
                              url: fallbackPosterUrl,
                              fit: BoxFit.cover,
                              errorWidget: const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 20),
                  ],
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        countdown,
                        style: TextStyle(
                          fontSize: compact
                              ? AppType.countdownCompact
                              : AppType.countdown,
                          fontWeight: FontWeight.w300,
                          letterSpacing: -2.0,
                          height: 0.85,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        CalendarFormat.fullDayDate(entry.date, today),
                        style: const TextStyle(
                          fontSize: AppType.subhead,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightButton extends StatelessWidget {
  const _SpotlightButton({
    required this.icon,
    required this.label,
    required this.primary,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: primary
            ? AppColors.textPrimary
            : Colors.white.withValues(alpha: 0.1),
        shape: StadiumBorder(
          side: BorderSide(
            color: primary ? Colors.transparent : AppColors.glassBorder,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: primary ? AppColors.background : AppColors.textPrimary,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w700,
                    color:
                        primary ? AppColors.background : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
