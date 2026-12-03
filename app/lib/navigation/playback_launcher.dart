import 'package:material_ui/material_ui.dart';

import '../screens/player/player_screen.dart';
import '../widgets/global/poster_launch_route.dart';
import 'search_route_observer.dart';

/// Une lecture demandée, telle que [PlayerScreen] la reçoit au départ.
class PlaybackRequest {
  const PlaybackRequest(
    this.media, {
    this.seasonNumber,
    this.resumeAtSeconds,
    this.startPaused = false,
  });

  /// Un `Media` ou un `HomeMediaItem`, comme [PlayerScreen.media].
  final Object media;
  final int? seasonNumber;

  /// Null : là où en est le compte.
  final int? resumeAtSeconds;
  final bool startPaused;
}

/// Lance [request] ailleurs que sur cet appareil ; vrai si elle y est partie,
/// faux pour la lire ici.
typedef PlaybackElsewhere = Future<bool> Function(
    BuildContext context, PlaybackRequest request);

/// Le seul point de départ des lectures hors du lecteur lui-même.
///
/// [play] est la lecture que la personne demande : elle partira sur la télé
/// que le téléphone pilote quand il en pilote une ([elsewhere]). [playHere]
/// est celle qui ne peut que rester ici : un lien partagé (pas de compte), une
/// séance « Regarder ensemble » qu'on rejoint, « Reprendre sur cet appareil »,
/// un ordre reçu d'une télécommande. Voir docs/telecommande-telephone.md, 3.2 ;
/// `test/playback_launcher_guard_test.dart` interdit de construire
/// [PlayerScreen] ailleurs.
abstract final class PlaybackLauncher {
  /// Posé par la télécommande du téléphone tant qu'elle pilote une télé ;
  /// nul, tout se lit ici.
  static PlaybackElsewhere? elsewhere;

  /// Le lecteur à ouvrir ; un test le remplace pour ne pas monter le vrai.
  @visibleForTesting
  static Widget Function(PlaybackRequest request) buildPlayer = _player;

  static Widget _player(PlaybackRequest request) => PlayerScreen(
        media: request.media,
        seasonNumber: request.seasonNumber,
        resumeAtSeconds: request.resumeAtSeconds,
        startPaused: request.startPaused,
      );

  /// [origin] : la carte touchée, d'où le lecteur grandit
  /// ([pushPosterLaunch]).
  static Future<void> play(
    BuildContext context,
    Object media, {
    int? seasonNumber,
    int? resumeAtSeconds,
    LaunchOrigin? origin,
  }) async {
    final request = PlaybackRequest(media,
        seasonNumber: seasonNumber, resumeAtSeconds: resumeAtSeconds);
    final redirect = elsewhere;
    if (redirect != null && await redirect(context, request)) return;
    if (!context.mounted) return;
    await _open(Navigator.of(context, rootNavigator: true), request,
        origin: origin);
  }

  /// Sur cet appareil, quoi qu'il arrive.
  static Future<void> playHere(
    NavigatorState navigator,
    Object media, {
    int? seasonNumber,
    int? resumeAtSeconds,
    bool startPaused = false,
  }) =>
      _open(
        navigator,
        PlaybackRequest(media,
            seasonNumber: seasonNumber,
            resumeAtSeconds: resumeAtSeconds,
            startPaused: startPaused),
      );

  static Future<void> _open(
    NavigatorState navigator,
    PlaybackRequest request, {
    LaunchOrigin? origin,
  }) {
    // Le nom de route dit aux observateurs (recherche, transitions, sons et
    // échelle de la TV) que c'est le lecteur.
    const settings = RouteSettings(name: SearchRouteObserver.playerRouteName);
    Widget build(BuildContext _) => buildPlayer(request);
    if (origin == null) {
      return navigator
          .push<void>(MaterialPageRoute(settings: settings, builder: build));
    }
    return pushPosterLaunch<void>(navigator,
        origin: origin, settings: settings, builder: build);
  }
}
