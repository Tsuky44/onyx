import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/calendar.dart';
import '../../models/media.dart';
import '../../models/media_request.dart';
import '../../navigation/detail_flight.dart';
import '../../navigation/search_route_observer.dart';
import '../../providers/library_provider.dart';
import '../../services/api_client.dart';
import '../../widgets/global/onyx_toast.dart';
import '../library/movie_detail_screen.dart';
import '../library/season_detail_screen.dart';
import '../player/player_screen.dart';
import '../requests/request_detail_launch.dart';

/// Ouvre la fiche d'une sortie du calendrier.
///
/// Un titre de la bibliothèque ouvre sa fiche du serveur, d'où l'épisode
/// déjà là se lance ; un titre demandé que le serveur n'a pas encore ouvre
/// sa fiche de demande, qui dit où il en est. Sans l'un ni l'autre, un
/// toast rappelle la sortie.
Future<void> openCalendarEntry(BuildContext context, CalendarEntry entry) {
  final movie = entry.kind == CalendarEntryKind.movie;
  final mediaId = entry.mediaId;
  if (mediaId != null) {
    return openMediaDetail(
      context,
      Media(
        id: mediaId,
        type: movie ? MediaType.movie : MediaType.show,
        title: entry.title,
        duration: 0,
        posterUrl: entry.posterUrl,
        tmdbId: entry.tmdbId,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      measureCard: false,
    );
  }
  final tmdbId = entry.tmdbId;
  if (tmdbId != null) {
    return openRequestDetail(
      context,
      RequestMediaItem(
        id: tmdbId,
        mediaType: movie ? RequestMediaType.movie : RequestMediaType.tv,
        title: entry.title,
        overview: '',
        posterPath: tmdbImagePath(entry.posterUrl),
        backdropPath: null,
        releaseDate: null,
        rating: 0,
        status: RequestMediaStatus.pending,
      ),
      measureCard: false,
    );
  }
  showOnyxToast(context, tr('{0} · {1}', [entry.title, entry.subtitle]));
  return Future.value();
}

/// Lance la lecture d'une sortie déjà présente sur le serveur, sinon retombe
/// sur l'ouverture de la fiche.
Future<void> playCalendarEntry(BuildContext context, CalendarEntry entry) {
  if (!entry.ready) return openCalendarEntry(context, entry);
  if (entry.kind == CalendarEntryKind.show && entry.episodeMediaId != null) {
    final episode = HomeMediaItem(
      media: Media(
        id: entry.episodeMediaId!,
        type: MediaType.episode,
        title: entry.episodeName ?? entry.title,
        duration: 0,
        posterUrl: entry.stillUrl ?? entry.posterUrl,
        seasonNumber: entry.seasonNumber,
        episodeNumber: entry.episodeNumber,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      currentPositionSeconds: 0,
      duration: 0,
      isFinished: false,
      showTitle: entry.title,
      showId: entry.mediaId,
      showPosterUrl: entry.posterUrl,
      episodeTitle: entry.episodeName,
    );
    return Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        settings:
            const RouteSettings(name: SearchRouteObserver.playerRouteName),
        builder: (_) => PlayerScreen(
          media: episode,
          seasonNumber: entry.seasonNumber,
        ),
      ),
    );
  }
  if (entry.kind == CalendarEntryKind.movie && entry.mediaId != null) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MovieDetailScreen(
          movie: Media(
            id: entry.mediaId!,
            type: MediaType.movie,
            title: entry.title,
            duration: 0,
            posterUrl: entry.posterUrl,
            tmdbId: entry.tmdbId,
            createdAt: DateTime.fromMillisecondsSinceEpoch(0),
          ),
          autoPlay: true,
        ),
      ),
    );
  }
  return openCalendarEntry(context, entry);
}

/// Ouvre la saison précédente de [entry] pour la revoir avant la sortie
/// attendue, ou retombe sur la fiche de la série si elle n'est pas en
/// bibliothèque.
Future<void> openCalendarRewatchSeason(
  BuildContext context,
  CalendarEntry entry,
) async {
  final mediaId = entry.mediaId;
  final nextSeason = entry.seasonNumber ?? 0;
  if (entry.kind != CalendarEntryKind.show ||
      mediaId == null ||
      nextSeason <= 1) {
    return openCalendarEntry(context, entry);
  }
  final targetSeason = nextSeason - 1;
  final show = Media(
    id: mediaId,
    type: MediaType.show,
    title: entry.title,
    duration: 0,
    posterUrl: entry.posterUrl,
    tmdbId: entry.tmdbId,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  );

  List<Media>? seasons = Provider.of<LibraryProvider?>(context, listen: false)
      ?.cachedSeasons(mediaId);
  if (seasons == null) {
    final api = Provider.of<ApiClient?>(context, listen: false);
    if (api != null) {
      try {
        seasons = await api.getShowSeasons(mediaId);
      } catch (_) {
        // Repli sur la fiche de la série si la liste des saisons échoue.
        seasons = null;
      }
    }
  }
  if (!context.mounted) return;
  if (seasons != null) {
    for (final season in seasons) {
      if (season.effectiveSeasonNumber == targetSeason) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SeasonDetailScreen(show: show, season: season),
          ),
        );
        return;
      }
    }
  }
  return openCalendarEntry(context, entry);
}

/// Le chemin TMDB d'une URL d'image TMDB (« …/t/p/w342/abc.jpg » →
/// « /abc.jpg »), que la fiche de demande remet à sa taille. Null pour une
/// image qui ne vient pas de TMDB.
@visibleForTesting
String? tmdbImagePath(String? url) {
  if (url == null) return null;
  final match =
      RegExp(r'^https://image\.tmdb\.org/t/p/[^/]+(/.+)$').firstMatch(url);
  return match?.group(1);
}
