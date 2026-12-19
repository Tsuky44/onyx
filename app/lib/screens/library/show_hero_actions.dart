import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../models/watch_list.dart';
import '../../providers/auth_provider.dart';
import '../../services/download_manager.dart';
import '../../theme/app_icons.dart';
import '../../tv/tv_mode.dart';
import '../../widgets/global/add_to_list_button.dart';
import '../../widgets/global/detail_actions.dart';
import '../../widgets/global/detail_more_button.dart';
import '../../widgets/global/detail_more_items.dart';
import '../../widgets/global/follow_show_button.dart';
import '../../widgets/global/onyx_menu.dart';
import '../../widgets/global/season_download_target.dart';
import '../../services/cast/cast_playback.dart' show CastMedia;
import '../../services/cast/cast_support.dart';
import '../../widgets/global/cast_button.dart';
import '../../widgets/global/send_to_device_button.dart';
import '../../widgets/global/share_media_dialog.dart';
import '../../widgets/global/share_media_button.dart';
import 'child_title_items.dart';
import 'title_age_dialog.dart';
import 'widgets/show_metadata_menu.dart';

/// La rangée d'actions de la fiche d'une série, sortie de
/// `show_detail_screen.dart` qui frôlait les 800 lignes (ADR-0052).
///
/// Hors TV : Lecture, « Ma liste », puis « Plus » qui range le reste, groupé
/// par usage, l'administration à part (ADR-0132). Sur un téléviseur, la
/// rangée de ronds d'avant, intacte : la TV a sa propre refonte (ADR-0112).
class ShowHeroActions extends StatelessWidget {
  const ShowHeroActions({
    super.key,
    required this.show,
    required this.playLabel,
    required this.onPlay,
    required this.progress,
    required this.progressLabel,
    required this.episodes,
    required this.hasPlayableEpisode,
    required this.seasonNumber,
    required this.seasonBusy,
    required this.onSetSeasonWatched,
    required this.seasons,
    required this.onSetShowWatched,
    required this.onRedetect,
    required this.onPickOnTmdb,
    required this.onChangePoster,
    this.nextAirDate,
    this.nextAirCaption,
    this.sendTarget,
  });

  final Media show;
  final String playLabel;
  final VoidCallback? onPlay;
  final double? progress;
  final String? progressLabel;

  /// Les épisodes de la saison affichée.
  final List<HomeMediaItem> episodes;

  /// Une saison au moins se lit : sans ça, le serveur refuserait le lien.
  final bool hasPlayableEpisode;
  final int? seasonNumber;
  final bool seasonBusy;
  final Future<void> Function(List<HomeMediaItem> episodes, bool watched)
      onSetSeasonWatched;

  /// Toutes les saisons de la série, avec leurs décomptes « vu » : de quoi
  /// savoir si la série entière l'est.
  final List<Media> seasons;
  final Future<void> Function(bool watched) onSetShowWatched;
  final VoidCallback onRedetect;
  final VoidCallback onPickOnTmdb;
  final VoidCallback onChangePoster;
  final String? nextAirDate;
  final String? nextAirCaption;

  /// L'épisode que « Lecture » lancerait, pour l'envoyer sur un appareil.
  final HomeMediaItem? sendTarget;

  @override
  Widget build(BuildContext context) {
    final isTv = TvScope.of(context);
    return DetailActions(
      playLabel: playLabel,
      onPlay: onPlay,
      // Même chose que sur un film : la télécommande part de Lecture.
      autofocusPlay: TvMode.isTv,
      progress: progress,
      progressLabel: progressLabel,
      secondary: isTv
          ? [
              FollowShowButton(
                show: show,
                nextAirDate: nextAirDate,
                nextAirCaption: nextAirCaption,
              ),
              AddToListButton(title: ListableTitle.server(show)),
              ShareCollectionButton(
                mediaId: show.id,
                title: show.title,
                tooltip: tr('Partager la série par lien'),
                hasPlayableEpisode: hasPlayableEpisode,
              ),
              if (_showWatchedItems(this) case final items
                  when items.isNotEmpty)
                OnyxMenuButton<VoidCallback>(
                  tooltip: tr('Marquer la série'),
                  icon: AppIcons.watched,
                  enabled: !seasonBusy,
                  onSelected: (action) => action(),
                  items: items,
                ),
              ShowMetadataMenu(
                onRedetect: onRedetect,
                onPickOnTmdb: onPickOnTmdb,
                onChangePoster: onChangePoster,
              ),
            ]
          : [
              FollowShowButton(
                show: show,
                nextAirDate: nextAirDate,
                nextAirCaption: nextAirCaption,
              ),
              AddToListButton(title: ListableTitle.server(show), named: true),
              if (sendTarget case final target?)
                SendToDeviceButton(
                  mediaId: target.media.id,
                  title: target.episodeTitle ?? target.media.title,
                  resumeAt:
                      !target.isFinished && target.currentPositionSeconds > 0
                          ? Duration(seconds: target.currentPositionSeconds)
                          : null,
                ),
              // Seulement là où la diffusion existe : une entrée vide laisserait
              // son écart dans la rangée.
              if (sendTarget case final target?
                  when CastSupport.canCast(target.media.id))
                CastButton(
                  media: CastMedia(
                    id: target.media.id,
                    title: show.title,
                    subtitle: target.episodeTitle ?? target.media.title,
                    posterUrl: target.displayPosterUrl,
                    durationSeconds: target.effectiveDuration,
                  ),
                  resumeAt:
                      !target.isFinished && target.currentPositionSeconds > 0
                          ? Duration(seconds: target.currentPositionSeconds)
                          : null,
                ),
              _ShowMoreButton(actions: this),
            ],
    );
  }
}

class _ShowMoreButton extends StatefulWidget {
  const _ShowMoreButton({required this.actions});

  final ShowHeroActions actions;

  @override
  State<_ShowMoreButton> createState() => _ShowMoreButtonState();
}

class _ShowMoreButtonState extends State<_ShowMoreButton> {
  final GlobalKey _anchor = GlobalKey();

  /// « Corriger la fiche… » a deux voies : le second menu s'ouvre à la place
  /// du premier, au même endroit, plutôt que d'aligner trois lignes
  /// d'administration dans un menu de tous les jours.
  Future<void> _fixMetadata() async {
    final a = widget.actions;
    final pick = await showOnyxMenu<VoidCallback>(
      context: context,
      anchorKey: _anchor,
      items: [
        OnyxMenuItem(
          value: a.onRedetect,
          icon: AppIcons.identify,
          label: tr('Relancer la détection auto'),
          subtitle: tr('À partir du dossier / fichiers locaux'),
        ),
        OnyxMenuItem(
          value: a.onPickOnTmdb,
          icon: AppIcons.search,
          label: tr('Choisir sur TMDB'),
          subtitle: tr('Correction manuelle de la fiche'),
        ),
      ],
    );
    if (pick != null && mounted) pick.value();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.actions;
    final auth = context.watch<AuthProvider>();
    final manager = context.watch<DownloadManager>();
    final season = a.seasonNumber;

    final available = [
      for (final episode in a.episodes)
        if (episode.isAvailable && episode.media.type == MediaType.episode)
          episode,
    ];
    final unwatched = [
      for (final episode in available)
        if (!episode.isFinished) episode,
    ];
    final allWatched = unwatched.isEmpty;
    final download = seasonDownloadMenuItem(
      context,
      manager,
      SeasonDownloadTarget(
        episodes: a.episodes,
        showTitle: a.show.title,
        showId: a.show.id,
        showPosterUrl: a.show.posterUrl,
        seasonNumber: season,
      ),
    );

    return ChildTitleItems(
      media: a.show,
      builder: (childItems) => DetailMoreButton(anchorKey: _anchor, items: [
        if (available.isNotEmpty)
          OnyxMenuItem(
            value: () => a.onSetSeasonWatched(
                allWatched ? available : unwatched, !allWatched),
            enabled: !a.seasonBusy,
            icon: allWatched ? AppIcons.watchedFilled : AppIcons.watched,
            label: switch ((allWatched, season)) {
              (false, null) => tr('Marquer la saison comme vue'),
              (false, final n?) => tr('Marquer la saison {0} comme vue', [n]),
              (true, null) => tr('Marquer la saison comme non vue'),
              (true, final n?) =>
                tr('Marquer la saison {0} comme non vue', [n]),
            },
          ),
        ..._showWatchedItems(a),
        if (download != null) download,
        if (auth.permissions.shareMedia &&
            a.hasPlayableEpisode &&
            a.show.id > 0)
          OnyxMenuItem(
            value: () => showShareMediaDialog(
              context,
              api: auth.apiClient,
              mediaId: a.show.id,
              title: a.show.title,
              collection: true,
            ),
            icon: AppIcons.link,
            label: tr('Partager la série'),
          ),
        ...childItems,
        // Le serveur réserve ces routes à `manage_library` (ADR-0001) : sans
        // ce droit, la section n'existe pas.
        if (auth.permissions.manageLibrary) ...[
          OnyxMenuItem(
            value: _fixMetadata,
            icon: AppIcons.identify,
            label: tr('Corriger la fiche…'),
            section: tr('Administration'),
          ),
          OnyxMenuItem(
            value: a.onChangePoster,
            icon: AppIcons.poster,
            label: tr('Changer l’affiche…'),
          ),
          if (auth.currentUser?.supportsChildMode ?? false)
            titleAgeMenuItem(context, auth.apiClient, a.show),
        ],
      ]),
    );
  }
}

/// « Marquer la série comme vue / non vue », toutes saisons confondues.
///
/// Seules comptent les saisons que le serveur possède. Avec une seule saison,
/// rien : la ligne de la saison fait déjà le même geste. « Vue » tant qu'un
/// épisode reste à voir, « non vue » dès qu'un épisode est vu ou entamé : une
/// série à moitié vue offre les deux.
List<OnyxMenuItem<VoidCallback>> _showWatchedItems(ShowHeroActions a) {
  final held = [
    for (final season in a.seasons)
      if ((season.availableEpisodeCount ?? 0) > 0) season,
  ];
  if (held.length < 2) return const [];
  final allWatched = held.every((s) => s.isFullyWatched);
  final anyProgress = held.any((s) =>
      (s.watchedEpisodeCount ?? 0) > 0 || (s.startedEpisodeCount ?? 0) > 0);
  return [
    if (!allWatched)
      OnyxMenuItem(
        value: () => a.onSetShowWatched(true),
        enabled: !a.seasonBusy,
        icon: AppIcons.watched,
        label: tr('Marquer la série comme vue'),
      ),
    if (anyProgress)
      OnyxMenuItem(
        value: () => a.onSetShowWatched(false),
        enabled: !a.seasonBusy,
        icon: AppIcons.watchedFilled,
        label: tr('Marquer la série comme non vue'),
        destructive: true,
      ),
  ];
}
