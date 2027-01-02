import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../widgets/settings_ui.dart' show SettingsPill, UserAvatar;
import 'storage_target.dart';
import 'storage_texts.dart';

/// La marge de la fiche, de son image à son pied.
const double kStorageDetailInset = 20;

/// Une section de la fiche, sous un filet : un titre, une précision au bout de
/// sa ligne, et son contenu.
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
      padding: const EdgeInsets.fromLTRB(
          kStorageDetailInset, 16, kStorageDetailInset, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, thickness: 1, color: AppColors.glassBorder),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 2,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (note != null) Text(note, style: _quiet),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

const _quiet = TextStyle(
  color: AppColors.textSecondary,
  fontSize: AppType.subhead,
  height: 1.4,
);

const _name = TextStyle(
  color: AppColors.textPrimary,
  fontSize: AppType.body,
  fontWeight: FontWeight.w600,
);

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
    final most = seasons.fold<int>(0, (most, s) => math.max(most, s.size));
    return StorageDetailSection(
      title: tr('Saisons'),
      note: seasons.length > 1 ? tr('Supprimables une par une') : null,
      children: [
        if (seasons.isEmpty)
          Text(tr('Aucune saison sur le disque.'), style: _quiet),
        for (final season in seasons)
          _SeasonRow(
            season: season,
            most: most,
            blocked: blocked,
            onDelete: () => onDelete(season),
          ),
      ],
    );
  }
}

class _SeasonRow extends StatelessWidget {
  const _SeasonRow({
    required this.season,
    required this.most,
    required this.blocked,
    required this.onDelete,
  });

  final StorageSeason season;

  /// Le poids de la plus lourde : les barres se comparent entre elles.
  final int most;
  final String? blocked;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final name = storageSeasonName(season);
    final episodes = storageEpisodes(season.episodeCount);
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Tooltip(
            message: '$name · $episodes',
            excludeFromSemantics: true,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              semanticsLabel: '$name, $episodes',
              style: _name.copyWith(fontSize: AppType.subhead),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 5,
          child: _Bar(
            fraction: most <= 0 ? 0 : season.size / most,
            color: AppColors.textSecondary,
            height: 6,
          ),
        ),
        const SizedBox(width: 12),
        Text(
          formatBytes(season.size),
          style: _name.copyWith(
            fontSize: AppType.subhead,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: storageDeleteLabel(name, blocked: blocked),
          onPressed: blocked == null ? onDelete : null,
          icon: const Icon(AppIcons.delete, size: 17),
        ),
      ],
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
          Text(
            tr('Personne ne l’a encore lancé.'),
            style: _quiet.copyWith(color: AppColors.warning),
          ),
        for (var i = 0; i < viewers.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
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
    final line = Text(
      [
        storageViewerText(viewer, show: show),
        if (last != null) storageAgo(last),
      ].join(' · '),
      style: _quiet,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ExcludeSemantics(child: UserAvatar(viewer.username, size: 32)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      viewer.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _name,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(tr('{0} %', [(viewer.fraction * 100).round()]),
                      style: _name),
                ],
              ),
              const SizedBox(height: 6),
              _Bar(
                fraction: viewer.fraction,
                color:
                    viewer.finished ? AppColors.success : AppColors.progress,
                height: 4,
              ),
              const SizedBox(height: 6),
              if (last == null)
                line
              else
                Tooltip(message: storageExactDate(last), child: line),
              if (viewer.seasons.length > 1) ...[
                const SizedBox(height: 8),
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
        ),
      ],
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
            color: AppColors.glassFill,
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
                color: season.fraction >= 1
                    ? AppColors.success
                    : AppColors.progress,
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
  const _Bar({
    required this.fraction,
    required this.color,
    required this.height,
  });

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(height / 2),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: height,
            color: color,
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
      title: requests.length > 1 ? tr('Demandes') : tr('Demande'),
      children: [
        if (requests.isEmpty)
          Text(tr('Personne ne l’a demandé : ajouté à la main.'),
              style: _quiet),
        for (var i = 0; i < requests.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          StorageReadable(child: _RequestRow(request: requests[i])),
        ],
      ],
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({required this.request});

  final StorageRequest request;

  @override
  Widget build(BuildContext context) {
    final date = request.requestedAt;
    final name = request.requester.isEmpty
        ? tr('Compte supprimé')
        : request.requester;
    final text = [
      if (date != null) storageAgo(date),
      if (request.seasons.isNotEmpty)
        tr('Saisons {0}', [request.seasons.join(', ')]),
    ].join(' · ');
    final line = Text(text, style: _quiet);
    return Row(
      children: [
        ExcludeSemantics(child: UserAvatar(request.requester, size: 32)),
        const SizedBox(width: 12),
        Expanded(
          // « Partiellement disponible » passe dessous sur un petit téléphone.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _name),
                  if (text.isNotEmpty)
                    if (date == null)
                      line
                    else
                      Tooltip(message: storageExactDate(date), child: line),
                ],
              ),
              SettingsPill(
                storageRequestStatus(request.status),
                color: switch (request.status) {
                  'available' => AppColors.success,
                  'declined' => AppColors.error,
                  'pending' => AppColors.warning,
                  _ => null,
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Où le titre est rangé sur le disque du serveur.
class StorageLocation extends StatelessWidget {
  const StorageLocation({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return StorageDetailSection(
      title: tr('Sur le serveur'),
      children: [
        StorageReadable(
          child: SelectableText(
            path,
            style: _quiet,
          ),
        ),
      ],
    );
  }
}
