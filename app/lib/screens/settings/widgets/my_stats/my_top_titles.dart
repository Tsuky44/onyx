import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../navigation/detail_flight.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';
import '../media_thumb.dart';
import '../settings_ui.dart';
import 'my_stats_titles.dart';

/// « Mes titres les plus regardés » en affiches : cinq sur un écran large,
/// trois par ligne sur un téléphone. Un film ouvre sa fiche ; une série,
/// rangée par son titre, n'a pas de numéro à ouvrir.
class MyTopTitlesGroup extends StatelessWidget {
  const MyTopTitlesGroup(this.media, {super.key});

  final List<StatBucket> media;

  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: tr('Mes titres les plus regardés'),
      subtitle: tr('Classés au temps passé devant'),
      padded: true,
      children: [
        if (media.isEmpty)
          SettingsEmptyNote(tr('Aucune lecture sur cette période.'))
        else
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 520 ? _shown : 3;
            const gap = 12.0;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 16,
              children: [
                for (final (i, item) in media.take(_shown).indexed)
                  SizedBox(
                    width: width,
                    child: _TopTitle(rank: i + 1, media: item, width: width),
                  ),
              ],
            );
          }),
      ],
    );
  }
}

class _TopTitle extends StatelessWidget {
  const _TopTitle({
    required this.rank,
    required this.media,
    required this.width,
  });

  final int rank;
  final StatBucket media;
  final double width;

  /// Le numéro d'un film (« media:42 ») ; null pour une série.
  int? get _mediaId => media.key.startsWith('media:')
      ? int.tryParse(media.key.substring('media:'.length))
      : null;

  @override
  Widget build(BuildContext context) {
    final id = _mediaId;
    final isShow = media.mediaType == 'show';
    final detail = [
      if (media.secondary.isNotEmpty) media.secondary,
      trPlural(media.plays, '{0} lecture', '{0} lectures'),
    ].join(' · ');
    return StatsRowFocus(
      onSelect: id == null
          ? null
          : () => openMediaDetail(
                context,
                Media(
                  id: id,
                  type: isShow ? MediaType.show : MediaType.movie,
                  title: media.label,
                  duration: 0,
                  posterUrl: media.posterUrl.isEmpty ? null : media.posterUrl,
                  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
                ),
                measureCard: false,
              ),
      child: Semantics(
        label: tr('{0}, n° {1}, {2}',
            [media.label, rank, formatWatchTime(media.watchedSeconds)]),
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                MediaThumb(
                    posterUrl: media.posterUrl, width: width, isShow: isShow),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.posterTag,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$rank',
                      style: const TextStyle(
                        fontSize: AppType.caption,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              media.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: AppType.subhead, fontWeight: FontWeight.w600),
            ),
            Text(
              tr('{0} · {1}', [formatWatchTime(media.watchedSeconds), detail]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: AppType.footnote),
            ),
          ],
        ),
      ),
    );
  }
}
