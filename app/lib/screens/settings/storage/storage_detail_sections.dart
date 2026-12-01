import 'package:material_ui/material_ui.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../widgets/settings_ui.dart'
    show SettingsEmptyNote, SettingsPill, UserAvatar;
import 'storage_target.dart';
import 'storage_texts.dart';

/// Une section du détail : un titre, une précision, ses lignes.
class StorageDetailSection extends StatelessWidget {
  const StorageDetailSection({
    super.key,
    required this.title,
    required this.children,
    this.note,
  });

  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (note != null)
                Text(
                  note,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

/// Le fond d'une ligne de section.
class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding ?? const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.glassFill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      );
}

/// Les saisons sur le disque, chacune avec son poids et sa suppression.
class StorageSeasons extends StatelessWidget {
  const StorageSeasons({
    super.key,
    required this.seasons,
    required this.onDelete,
    this.blocked,
  });

  final List<StorageSeason> seasons;

  /// Pourquoi aucune saison ne peut être supprimée ; nul, elles le peuvent.
  final String? blocked;
  final ValueChanged<StorageSeason> onDelete;

  @override
  Widget build(BuildContext context) {
    final episodes = seasons.fold<int>(0, (sum, s) => sum + s.episodeCount);
    final named = trPlural(seasons.length, '{0} saison', '{0} saisons');
    return StorageDetailSection(
      title: tr('Saisons'),
      note:
          seasons.isEmpty ? null : '$named · ${storageEpisodes(episodes)}',
      children: [
        if (seasons.isEmpty)
          SettingsEmptyNote(tr('Aucune saison sur le disque.')),
        for (var i = 0; i < seasons.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          _SeasonRow(
            season: seasons[i],
            blocked: blocked,
            onDelete: () => onDelete(seasons[i]),
          ),
        ],
      ],
    );
  }
}

class _SeasonRow extends StatelessWidget {
  const _SeasonRow({
    required this.season,
    required this.blocked,
    required this.onDelete,
  });

  final StorageSeason season;
  final String? blocked;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final name = storageSeasonName(season);
    return _Card(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${formatBytes(season.size)} · '
                    '${storageEpisodes(season.episodeCount)}',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppType.subhead,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: storageDeleteLabel(name, blocked: blocked),
            onPressed: blocked == null ? onDelete : null,
            icon: const Icon(AppIcons.delete, size: 20),
          ),
        ],
      ),
    );
  }
}

/// L'activité de chaque compte : sa barre, où il en est, sa dernière lecture
/// et, pour une série, son avancement saison par saison.
class StorageViewers extends StatelessWidget {
  const StorageViewers({super.key, required this.details});

  final StorageDetails details;

  @override
  Widget build(BuildContext context) {
    final viewers = details.viewers;
    return StorageDetailSection(
      title: tr('Qui regarde'),
      children: [
        if (viewers.isEmpty)
          SettingsEmptyNote(tr('Aucun compte ne l’a encore lancé.')),
        for (var i = 0; i < viewers.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          StorageReadable(
            child: StorageViewerCard(
              viewer: viewers[i],
              show: details.isShow,
            ),
          ),
        ],
      ],
    );
  }
}

class StorageViewerCard extends StatelessWidget {
  const StorageViewerCard({
    super.key,
    required this.viewer,
    required this.show,
  });

  final StorageViewer viewer;
  final bool show;

  @override
  Widget build(BuildContext context) {
    final last = viewer.lastPlayedAt;
    final percent = tr('{0} %', [(viewer.fraction * 100).round()]);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(child: UserAvatar(viewer.username, size: 32)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  viewer.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                percent,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _Bar(fraction: viewer.fraction, done: viewer.finished, height: 6),
          const SizedBox(height: 8),
          Text(
            storageViewerText(viewer, show: show),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.subhead,
              height: 1.4,
            ),
          ),
          if (last != null)
            Tooltip(
              message: storageExactDate(last),
              child: Text(
                tr('Dernière lecture {0}', [storageAgo(last)]),
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: AppType.footnote,
                  height: 1.5,
                ),
              ),
            ),
          if (viewer.seasons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final season in viewer.seasons)
                  _SeasonProgress(season: season),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// « S2 », sa barre et son pourcentage.
class _SeasonProgress extends StatelessWidget {
  const _SeasonProgress({required this.season});

  final StorageViewerSeason season;

  @override
  Widget build(BuildContext context) {
    final tooltip = tr('Saison {0} : {1} épisodes vus sur {2}',
        [season.number, season.watched, season.total]);
    final scale = MediaQuery.textScalerOf(context).scale(AppType.caption) /
        AppType.caption;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        label: tooltip,
        excludeSemantics: true,
        child: Container(
          width: 56 * scale,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            children: [
              Text(
                tr('S{0}', [season.number]),
                maxLines: 1,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              _Bar(
                fraction: season.fraction,
                done: season.fraction >= 1,
                height: 4,
              ),
              const SizedBox(height: 4),
              Text(
                tr('{0} %', [(season.fraction * 100).round()]),
                maxLines: 1,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.caption,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.done, required this.height});

  final double fraction;
  final bool done;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(height / 2),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: height,
            color: done ? AppColors.success : AppColors.progress,
            backgroundColor: AppColors.surfaceHover,
          ),
        ),
      );
}

/// Qui a demandé le titre, quand, quelles saisons, et où en est la demande.
class StorageRequests extends StatelessWidget {
  const StorageRequests({super.key, required this.requests});

  final List<StorageRequest> requests;

  @override
  Widget build(BuildContext context) {
    return StorageDetailSection(
      title: tr('Demandes'),
      children: [
        if (requests.isEmpty)
          SettingsEmptyNote(tr('Personne ne l’a demandé : ajouté à la main.')),
        for (var i = 0; i < requests.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          StorageReadable(child: _RequestCard(request: requests[i])),
        ],
      ],
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request});

  final StorageRequest request;

  @override
  Widget build(BuildContext context) {
    final date = request.requestedAt;
    final line = [
      if (date != null)
        tr('Demandé le {0}', [LocaleFormats.longDate(date)]),
      if (request.seasons.isNotEmpty)
        tr('Saisons {0}', [request.seasons.join(', ')]),
    ].join(' · ');
    return _Card(
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                request.requester.isEmpty
                    ? tr('Compte supprimé')
                    : request.requester,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (line.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  line,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
          SettingsPill(storageRequestStatus(request.status)),
        ],
      ),
    );
  }
}
