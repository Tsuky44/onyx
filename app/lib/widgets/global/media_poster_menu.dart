import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../models/watch_list.dart';
import '../../navigation/playback_launcher.dart';
import '../../providers/home_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/watch_lists_provider.dart';
import '../../services/api_client.dart';
import '../../services/download_manager.dart';
import '../../theme/app_icons.dart';
import '../../tv/tv_mode.dart';
import '../../utils/format.dart';
import 'add_to_list_sheet.dart';
import 'detail_more_items.dart';
import 'onyx_menu.dart';
import 'poster_flip/poster_flip_menu.dart';
import 'poster_launch_route.dart';

/// Le menu d'une affiche de la bibliothèque : elle se retourne comme une
/// carte « Reprendre » (`showPosterFlipMenu`) et porte au dos lecture, fiche,
/// listes, vu et téléchargement.
///
/// Le dos s'ouvre tout de suite, avec ce que la grille sait déjà. Ce que seul
/// le serveur sait s'y écrit quand il répond : l'épisode à reprendre d'une
/// série, et si le titre est déjà dans une liste du compte.
abstract final class MediaPosterMenu {
  /// Un film ou une série : une saison ou un épisode n'ont pas ce menu.
  static bool offeredFor(Media media) =>
      media.type == MediaType.movie || media.type == MediaType.show;

  /// [item] : la progression du film, quand la grille la porte. [watched] :
  /// le film est vu (une série le dit par ses décomptes). [onDetails] ouvre
  /// la fiche comme le fait un appui sur la carte.
  static Future<void> open(
    BuildContext context, {
    required PosterFlipSource source,
    required Media media,
    HomeMediaItem? item,
    bool watched = false,
    required VoidCallback onDetails,
  }) =>
      _MediaPosterMenuRun(
        source: source,
        media: media,
        item: item,
        watched: watched || (item?.isFinished ?? false),
        onDetails: onDetails,
      ).run(context);
}

enum _Action { play, details, list, watched, download }

/// Une ouverture du menu : ce qu'elle sait, ce qu'elle apprend, puis l'action.
class _MediaPosterMenuRun {
  _MediaPosterMenuRun({
    required this.source,
    required this.media,
    required this.item,
    required this.watched,
    required this.onDetails,
  });

  final PosterFlipSource source;
  final Media media;
  final HomeMediaItem? item;
  final bool watched;
  final VoidCallback onDetails;

  bool get _isShow => media.type == MediaType.show;

  bool _listsSupported = false;
  bool _inList = false;
  OnyxMenuItem<VoidCallback>? _download;

  /// L'épisode qu'une série reprendrait, une fois le serveur entendu.
  HomeMediaItem? _episode;

  late final ValueNotifier<PosterFlipContent<_Action>> _content;
  bool _closed = false;

  Future<void> run(BuildContext context) async {
    final lists = context.read<WatchListsProvider>();
    final api = context.read<ApiClient>();
    _listsSupported = lists.isSupported;
    final movie = item;
    // Un téléviseur ne télécharge pas ; une série se télécharge par saison,
    // depuis sa fiche.
    _download = movie == null || _isShow || TvScope.of(context)
        ? null
        : mediaDownloadMenuItem(context, DownloadManager.instance, movie);
    _content = ValueNotifier(_build());

    if (_listsSupported) unawaited(_probeLists(lists));
    final resume = _isShow ? _resumeEpisode(api) : null;

    try {
      final action = await showPosterFlipMenu<_Action>(
        context: context,
        posterKey: source.key,
        poster: source.poster,
        title: media.title,
        content: _content,
      );
      _closed = true;
      if (action == null || !context.mounted) return;
      await _perform(context, action, resume);
    } finally {
      _closed = true;
      _content.dispose();
    }
  }

  void _publish() {
    if (!_closed) _content.value = _build();
  }

  Future<void> _probeLists(WatchListsProvider lists) async {
    try {
      final found = await lists.membership(ListableTitle.server(media));
      _inList = found.any((list) => list.contains);
      _publish();
    } catch (e) {
      // Le signet n'est qu'un indice : sans réponse il reste creux, et la
      // feuille dira le vrai état à l'ouverture.
      debugPrint('MediaPosterMenu: membership unavailable: $e');
    }
  }

  Future<HomeMediaItem?> _resumeEpisode(ApiClient api) async {
    try {
      final response = await api.getShowResumeEpisode(media.id);
      _episode = response.hasEpisode ? response.episode : null;
      _publish();
      return _episode;
    } catch (e) {
      // Sans épisode à reprendre, « Lecture » ouvre la fiche de la série.
      debugPrint('MediaPosterMenu: resume episode unavailable: $e');
      return null;
    }
  }

  bool get _movieInProgress {
    final movie = item;
    return movie != null &&
        !watched &&
        movie.currentPositionSeconds > 0 &&
        movie.percentWatched < 0.99;
  }

  bool get _resuming => _isShow ? media.isPartiallyWatched : _movieInProgress;

  /// Tout ce que le serveur possède de la série est vu.
  bool get _allWatched => _isShow ? media.isFullyWatched : watched;

  String? get _subtitle {
    final parts = <String>[];
    if (_isShow) {
      final episode = _episode;
      if (episode != null) {
        final where = episode.continueWatchingSubtitle;
        if (where != null) parts.add(where);
        if (episode.currentPositionSeconds > 0) {
          final remaining = formatRemaining(
              episode.effectiveDuration - episode.currentPositionSeconds);
          if (remaining != null) parts.add(remaining);
        }
      } else {
        final year = extractYear(media.releaseDate);
        if (year != null) parts.add(year);
        final left = media.remainingEpisodeCount;
        if (media.isPartiallyWatched && left > 0) {
          parts.add(tr('{0} épisode(s) à voir', [left]));
        }
      }
    } else if (_movieInProgress) {
      final remaining = formatRemaining(
          item!.effectiveDuration - item!.currentPositionSeconds);
      if (remaining != null) parts.add(remaining);
    } else {
      final year = extractYear(media.releaseDate);
      if (year != null) parts.add(year);
      final length = formatDuration(item?.effectiveDuration ?? media.duration);
      if (length.isNotEmpty) parts.add(length);
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  double? get _progress {
    if (_isShow) {
      final episode = _episode;
      if (episode == null || episode.currentPositionSeconds <= 0) return null;
      return episode.percentWatched;
    }
    return _movieInProgress ? item!.percentWatched : null;
  }

  PosterFlipContent<_Action> _build() {
    final download = _download;
    return PosterFlipContent(
      subtitle: _subtitle,
      progress: _progress,
      actions: [
        if (media.isAvailable)
          PosterFlipAction(
            value: _Action.play,
            label: _resuming ? tr('Reprendre') : tr('Lecture'),
            icon: AppIcons.play,
          ),
        PosterFlipAction(
          value: _Action.details,
          label: tr('Aller à l\'affiche'),
          icon: AppIcons.info,
        ),
        if (_listsSupported)
          PosterFlipAction(
            value: _Action.list,
            label: _inList ? tr('Dans vos listes') : tr('Ajouter à une liste'),
            icon: _inList ? AppIcons.inList : AppIcons.addToList,
          ),
        if (media.isAvailable)
          PosterFlipAction(
            value: _Action.watched,
            label: switch ((_isShow, _allWatched)) {
              (false, false) => tr('Marquer comme vu'),
              (false, true) => tr('Marquer comme non vu'),
              (true, false) => tr('Marquer comme vue'),
              (true, true) => tr('Marquer comme non vue'),
            },
            icon: _allWatched ? AppIcons.watchedFilled : AppIcons.watched,
          ),
        if (download != null)
          PosterFlipAction(
            value: _Action.download,
            label: download.label,
            icon: download.icon ?? AppIcons.download,
          ),
      ],
    );
  }

  Future<void> _perform(
    BuildContext context,
    _Action action,
    Future<HomeMediaItem?>? resume,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final library = context.read<LibraryProvider>();
    final home = context.read<HomeProvider>();
    try {
      switch (action) {
        case _Action.play:
          final Object? target = _isShow ? await resume : (item ?? media);
          if (!context.mounted) return;
          if (target == null) {
            onDetails();
            return;
          }
          await PlaybackLauncher.play(
            context,
            target,
            origin: LaunchOrigin.fromKey(source.key),
          );
          // Au retour du lecteur, la pastille et la barre de l'affiche
          // suivent, comme « Reprendre » sur l'accueil.
          unawaited(home.loadHome(silent: true));
          unawaited(library.refreshCatalogSilently());
        case _Action.details:
          onDetails();
        case _Action.list:
          await showAddToListSheet(context, ListableTitle.server(media));
        case _Action.watched:
          final target = !_allWatched;
          if (_isShow) {
            final changed = await library.setShowWatched(media.id, target);
            final plural = changed > 1 ? 's' : '';
            messenger.showSnackBar(SnackBar(
              content: Text(target
                  ? tr('{0} épisode{1} marqué{2} vu{3}',
                      [changed, plural, plural, plural])
                  : tr('Série marquée non vue')),
            ));
          } else {
            await library.setMediaWatched(media.id, target);
          }
          await home.loadHome(silent: true);
        case _Action.download:
          _download?.value();
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Action impossible : {0}', [e]))),
      );
    }
  }
}
