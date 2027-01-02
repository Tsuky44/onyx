import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/announcement.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/watch_list.dart';
import 'package:onyx/models/server_capabilities.dart';
import 'package:onyx/models/remote_control.dart';
import 'package:onyx/models/remote_state.dart';
import 'package:onyx/models/watch_party_invite.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_progress.dart';
import 'package:onyx/models/request_transfer.dart';
import 'package:onyx/models/retro.dart';
import 'package:onyx/models/tonight_answer.dart';
import 'package:onyx/models/tonight_idea.dart';
import 'package:onyx/models/password_reset.dart';
import 'package:onyx/models/push_offer.dart';
import 'package:onyx/models/request_feed.dart';
import 'package:onyx/models/notification_settings.dart';
import 'package:onyx/models/server_notice.dart';
import 'package:onyx/models/request_release.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/services/api_types.dart';
import 'package:onyx/services/hls_session.dart';

/// Le contrat entre le serveur et l'app, vu de l'app.
///
/// Les fichiers de `contract/`, à la racine du dépôt, sont ce que le serveur
/// écrit pour chaque réponse, tous champs remplis — `server/handlers/
/// contract_test.go` les tient à jour et échoue s'ils s'écartent du Go. Ici,
/// les `fromJson` de l'app les relisent : une clé renommée côté serveur, ou
/// un champ que l'app lit sous un autre nom, se voit dans ce test au lieu de
/// se lire `null` en silence sur un écran.
///
/// Les valeurs attendues viennent du générateur : un texte vaut
/// `<clé>-value`, sauf les énumérations et les dates.
Map<String, dynamic> _contract(String name) {
  final file = File('../contract/$name.json');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  test('la cloche, les réglages et les groupes de notifications', () {
    final bell = ServerBell.fromJson(_contract('notification_bell'));
    final notice = bell.items.single;
    expect(bell.revision, greaterThan(0));
    expect(notice.title, 'title-value');
    expect(notice.mediaTitle, 'media_title-value');
    expect(notice.thread, 'thread-value');
    expect(notice.steps.single.at, 'at-value');
    expect(notice.facts.single.value, 'value-value');
    expect(notice.actions.single.label, 'label-value');
    expect(notice.progress, greaterThan(0));

    final settings =
        NotificationSettings.fromJson(_contract('notification_settings'));
    expect(settings.groupName, 'name-value');
    expect(settings.devices.single.follows, isTrue);
    expect(settings.kinds.single.sample.body, 'body-value');
    expect(settings.kinds.single.on, isTrue);
    expect(settings.personal.toJson().keys,
        unorderedEquals((_contract('notification_settings')['personal'] as Map).keys));

    final groups = NoticeGroups.fromJson(_contract('notification_groups'));
    expect(groups.groups.single.members, isNotEmpty);
    expect(groups.groups.single.isDefault, isTrue);
    expect(groups.groups.single.kinds.values, contains(true));
    expect(groups.groups.single.toJson().keys,
        everyElement(isIn((_contract('notification_groups')['groups'] as List).single.keys)));
    expect(groups.people.single.username, 'username-value');
  });

  test('accueil : chaque rangée et les champs d\'une fiche', () {
    final home = HomeResponse.fromJson(_contract('home'));

    expect(home.continueWatching, hasLength(1));
    expect(home.recentMovies, hasLength(1));
    expect(home.recentShows, hasLength(1));
    expect(home.discoveryMovies, hasLength(1));
    expect(home.discoveryShows, hasLength(1));
    expect(home.addedForYou.single.by, 'by-value');
    expect(home.addedForYou.single.media.title, 'title-value');

    final item = home.continueWatching.single;
    expect(item.media.id, greaterThan(0));
    expect(item.media.title, 'title-value');
    expect(item.media.type, MediaType.episode);
    expect(item.media.posterUrl, 'poster_url-value');
    expect(item.media.overview, 'overview-value');
    expect(item.media.seasonNumber, greaterThan(0));
    expect(item.media.episodeNumber, greaterThan(0));
    expect(item.currentPositionSeconds, greaterThan(0));
    expect(item.duration, greaterThan(0));
    expect(item.isFinished, isTrue);
    expect(item.showTitle, 'show_title-value');
    expect(item.showPosterUrl, 'show_poster_url-value');
    expect(item.showId, greaterThan(0));
    expect(item.episodeTitle, 'episode_title-value');
    expect(item.updatedAt, isNotNull);
    expect(item.hasNewEpisode, isTrue);
    expect(item.nextInSaga, isTrue);
    expect(item.outroStart, greaterThan(0));

    expect(home.recentMovies.single.title, 'title-value');

    // La rangée d'une bibliothèque, sous le nom que le serveur lui donne.
    final row = home.libraries.single;
    expect(row.id, greaterThan(0));
    expect(row.name, 'name-value');
    expect(row.kind, LibraryKind.shows);
    expect(row.items.single.title, 'title-value');
  });

  test('fiche détaillée', () {
    final details = MediaDetails.fromJson(_contract('media_details'));

    expect(details.id, greaterThan(0));
    expect(details.tmdbId, greaterThan(0));
    expect(details.title, 'title-value');
    expect(details.originalTitle, 'original_title-value');
    expect(details.tagline, 'tagline-value');
    expect(details.overview, 'overview-value');
    expect(details.posterUrl, 'poster_url-value');
    expect(details.backdropUrl, 'backdrop_url-value');
    expect(details.logoUrl, 'logo_url-value');
    expect(details.releaseDate, '2020-01-02');
    expect(details.runtime, greaterThan(0));
    expect(details.duration, greaterThan(0));
    expect(details.voteAverage, greaterThan(0));
    expect(details.genres, ['genres-value']);
    expect(details.studios, ['studios-value']);
    expect(details.countries, ['countries-value']);
    expect(details.originalLanguage, 'original_language-value');
    expect(details.versions, hasLength(1));
    expect(details.versions.single.label, 'label-value');
  });

  test('épisode suivant, avec ses deux cartes de fin', () {
    final next = NextEpisodeResponse.fromJson(_contract('next_episode'));

    expect(next.hasNext, isTrue);
    expect(next.episode?.media.title, 'title-value');
    expect(next.episodeAudioLangs, ['episode_audio_langs-value']);
    expect(next.nextSeason, isNotNull);
    expect(next.upcomingEpisode, isNotNull);
    expect(next.upcomingEpisode!.missingCount, 35);
    expect(next.upcomingEpisode!.isSkipped, isTrue);

    final none = NextEpisodeResponse.fromJson(_contract('next_episode_none'));
    expect(none.hasNext, isFalse);
    expect(none.episode, isNull);
    expect(none.nextSeason, isNull);
    expect(none.upcomingEpisode, isNull);
  });

  test('épisode à reprendre', () {
    final resume = ShowResumeResponse.fromJson(_contract('show_resume'));
    expect(resume.hasEpisode, isTrue);
    expect(resume.seasonId, greaterThan(0));
    expect(resume.episode?.media.title, 'title-value');

    final none = ShowResumeResponse.fromJson(_contract('show_resume_none'));
    expect(none.hasEpisode, isFalse);
    expect(none.seasonId, isNull);
    expect(none.episode, isNull);
  });

  test('repères d\'intro et de générique', () {
    final stamps = EpisodeTimestamps.fromJson(_contract('episode_timestamps'));
    expect(stamps.introStart, greaterThan(0));
    expect(stamps.introEnd, greaterThan(0));
    expect(stamps.outroStart, greaterThan(0));
    expect(stamps.outroEnd, greaterThan(0));
  });

  test('pistes et échelle de qualité', () {
    final tracks = MediaTracks.fromJson(_contract('media_tracks'));
    expect(tracks.video, isNotNull);
    expect(tracks.audio, hasLength(1));
    expect(tracks.subtitles, hasLength(1));
    expect(tracks.qualities, hasLength(1),
        reason: 'une marche sans `key` ni `label` est écartée par l\'app');
    expect(tracks.sourceBitrateBps, greaterThan(0),
        reason: 'la qualité automatique choisit ses barreaux contre ce débit');
    expect(tracks.activeArea, isNotNull,
        reason: 'les modes d\'affichage zooment sur la zone utile (ADR-0067)');
    expect(tracks.qualities.single.fit, QualityTier.fitLimit,
        reason: 'chaque barreau porte sa tenue prévue sur ce serveur');

    // Un serveur sans tenue (plus ancien, ou profil pas prêt) : pas de fit,
    // et une tenue inconnue de cette version ne vaut rien.
    final legacy = QualityTier.fromJson(
        {'key': '1080p', 'label': '1080p', 'height': 1080});
    expect(legacy.fit, isNull);
    final unknown = QualityTier.fromJson(
        {'key': '1080p', 'label': '1080p', 'height': 1080, 'fit': 'peut-etre'});
    expect(unknown.fit, isNull);
  });

  test('santé d’une session HLS : avance, vitesse et suggestion', () {
    final health = HlsSessionHealth.tryParse(_contract('hls_health'));
    expect(health, isNotNull);
    expect(health!.aheadSeconds, greaterThan(0));
    expect(health.speed, greaterThan(0));
    expect(health.suggestedQuality, isNotEmpty,
        reason: 'le serveur suggère un barreau, l’Auto décide');

    // Un serveur d'avant la suggestion : l'avance et la vitesse seules.
    final legacy = HlsSessionHealth.tryParse({'ahead_seconds': 30, 'speed': 2});
    expect(legacy!.suggestedQuality, isNull);
    expect(HlsSessionHealth.tryParse({'speed': 2}), isNull);
    expect(HlsSessionHealth.tryParse('<html>'), isNull);
  });

  test('ce que le serveur annonce de lui-même', () {
    final info = ServerCapabilities.tryParse(_contract('ping'));
    expect(info, isNotNull);
    expect(info!.version, isNotEmpty);
    expect(info.playbackTicketVersion, 1);
    expect(info.supports(ServerCapabilities.progressLongPoll), isTrue);
    expect(info.supports(ServerCapabilities.mediaLanguage), isTrue);
    expect(info.supports(ServerCapabilities.watchedByCredits), isTrue);
    expect(info.supports(ServerCapabilities.libraries), isTrue);
    expect(info.supports(ServerCapabilities.announcements), isTrue);
    expect(info.supports(ServerCapabilities.activityLive), isTrue);
    expect(info.supports('une_capacite_inconnue'), isFalse);

    // Un serveur d'avant cette annonce : il répond, sans rien promettre.
    final legacy =
        ServerCapabilities.tryParse({'status': 'ok', 'message': 'x'});
    expect(legacy!.version, isNull);
    expect(legacy.playbackTicketVersion, isNull);
    expect(legacy.capabilities, isEmpty);

    expect(ServerCapabilities.tryParse('<html>'), isNull);
    expect(ServerCapabilities.tryParse({'status': 'down'}), isNull);
  });

  test('lectures en cours, en direct : position, rythme et silence', () {
    final live = LiveActivity.fromJson(_contract('activity_live'));
    expect(live.revision, 'revision-value');
    expect(live.hold, greaterThan(Duration.zero));

    final session = live.sessions.single;
    expect(session.sessionId, 'session_id-value');
    expect(session.mediaId, greaterThan(0));
    expect(session.positionSeconds, greaterThan(0));
    expect(session.durationSeconds, greaterThan(0));
    expect(session.paused, isTrue);
    expect(session.silent, isTrue);
    expect(session.live!.position, greaterThan(Duration.zero));
    expect(session.live!.rate, greaterThan(0));
    expect(session.live!.jump, greaterThan(0));

    final app = live.online!.single;
    expect(app.sessionId, session.sessionId,
        reason: 'le lien entre une app ouverte et ce qu’elle lit');
    expect(app.username, 'username-value');
    expect(app.avatar, 'avatar-value');
    expect(app.deviceName, 'device_name-value');
    expect(app.client, 'client-value');
    expect(app.userId, greaterThan(0));
    expect(app.isLocal, isTrue);
    expect(app.isCurrent, isTrue);
    expect(app.open, greaterThan(Duration.zero));
    expect(
        LiveActivity.fromJson(const {'revision': '1', 'sessions': []}).online,
        isNull,
        reason: 'un serveur d’avant ne dit pas « personne »');

    // Un serveur ou un lecteur d'avant : rien à faire défiler.
    final legacy = NowPlayingSession.fromJson(
        {'session_id': 'tv', 'position_seconds': 75, 'duration_seconds': 3515});
    expect(legacy.live, isNull);
    expect(legacy.silent, isFalse);
    expect(LivePosition.tryParse({'position_ms': 75000}), isNull);
  });

  test('journal des connexions', () {
    final file = File('../contract/app_visits.json');
    final visit = (jsonDecode(file.readAsStringSync()) as List)
        .map((e) => AppVisit.fromJson(e as Map<String, dynamic>))
        .single;
    expect(visit.id, greaterThan(0));
    expect(visit.userId, greaterThan(0));
    expect(visit.username, 'username-value');
    expect(visit.avatar, 'avatar-value');
    expect(visit.deviceName, 'device_name-value');
    expect(visit.client, 'client-value');
    expect(visit.isLocal, isTrue);
    expect(visit.newSession, isTrue);
    expect(visit.online, isTrue);
    expect(visit.startedAt.year, 2026);
    expect(visit.lastSeenAt.year, 2026);
  });

  // L'autre sens : ce que le lecteur envoie, sous les noms que lit
  // `PlaybackReport` dans server/handlers/activity.go.
  test('signal d’activité : l’avancée du lecteur', () {
    expect(
      const PlaybackPace(
        position: Duration(milliseconds: 75250),
        rate: 1.25,
        beat: Duration(seconds: 5),
        playId: 'ab12',
      ).toJson(),
      {
        'position_ms': 75250,
        'rate': 1.25,
        'beat_ms': 5000,
        'play_id': 'ab12',
      },
    );
    final source = File('../server/handlers/activity.go').readAsStringSync();
    for (final key in ['position_ms', 'rate', 'beat_ms', 'play_id']) {
      expect(source, contains('json:"$key"'));
    }
  });

  test('session HLS : le barreau servi, celui demandé, et l’avertissement', () {
    final session = HlsSession.fromJson(_contract('hls_start'));
    expect(session.sessionId, isNotEmpty);
    expect(session.masterUrl, isNotEmpty);
    expect(session.audioMap, hasLength(1));
    expect(session.subtitles, hasLength(1));
    expect(session.standby, isTrue);
    expect(session.quality, isNotEmpty);
    expect(session.requestedQuality, isNotEmpty,
        reason: 'l’Auto descendu dit quel barreau il avait demandé');
    expect(session.capacityWarning, HlsSession.capacityDegraded);
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.transcodeCapacity),
        isTrue,
        reason: 'l’app sait ainsi que `auto=1` est compris');

    // Un serveur d'avant le budget : ni avertissement ni barreau demandé.
    final legacy = HlsSession.fromJson({'session_id': 's', 'master_url': 'm'});
    expect(legacy.capacityWarning, isNull);
    expect(legacy.requestedQuality, isNull);
    expect(legacy.quality, isNull);
  });

  test('message de l’administrateur, et son absence', () {
    final announcement =
        ServerAnnouncement.fromEnvelope(_contract('announcement'));
    expect(announcement, isNotNull);
    expect(announcement!.id, isPositive);
    expect(announcement.title, 'title-value');
    expect(announcement.message, 'message-value');
    expect(announcement.createdAt, isNotNull);

    expect(ServerAnnouncement.fromEnvelope(_contract('announcement_none')),
        isNull);
  });

  test('affiches proposées pour une fiche', () {
    expect(
      ServerCapabilities.tryParse(_contract('ping'))!
          .supports(ServerCapabilities.posterPicker),
      isTrue,
    );

    final posters = RemotePosters.fromJson(_contract('remote_posters'));
    expect(posters.current, 'current-value');
    expect(posters.locked, isTrue);
    expect(posters.fanartEnabled, isTrue);
    final poster = posters.images.single;
    expect(poster.url, 'url-value');
    expect(poster.thumbUrl, 'thumb_url-value');
    expect(poster.source, 'source-value');
    expect(poster.language, 'language-value');
    expect(poster.width, isPositive);
    expect(poster.height, isPositive);
    expect(poster.rating, isPositive);
    expect(poster.votes, isPositive);
  });

  test('listes : les miennes, celles des autres, et leur contenu', () {
    expect(
      ServerCapabilities.tryParse(_contract('ping'))!
          .supports(ServerCapabilities.watchLists),
      isTrue,
    );

    final overview = WatchListsOverview.fromJson(_contract('watch_lists'));
    final later = overview.mine.single;
    expect(later.kind, WatchListKind.watchLater);
    expect(later.name, 'name-value');
    expect(later.description, 'description-value');
    expect(later.isShared, isTrue);
    expect(later.isMine, isTrue);
    expect(later.owner.id, isPositive);
    expect(later.owner.username, 'username-value');
    expect(later.itemCount, isPositive);
    expect(later.posters, ['posters-value']);
    expect(later.updatedAt, isNotNull);
    expect(later.containsItemId, isPositive);
    expect(later.canEdit, isTrue);
    expect(later.memberCount, isPositive);
    // La progression que la vue large montre (ADR-0159).
    expect(later.hasProgress, isTrue);
    expect(later.watchedCount, isPositive);
    expect(later.onServerCount, isPositive);
    expect(later.nextItem!.mediaId, isPositive);
    expect(later.nextItem!.mediaType, WatchListMediaType.show);
    expect(later.nextItem!.title, 'title-value');
    expect(overview.shared.single.kind, WatchListKind.custom);

    final detail = WatchListDetail.fromJson(_contract('watch_list'));
    expect(detail.list.kind, WatchListKind.custom);
    final member = detail.members.single;
    expect(member.id, isPositive);
    expect(member.username, 'username-value');
    expect(member.avatar, 'avatar-value');
    expect(
      ServerCapabilities.tryParse(_contract('ping'))!
          .supports(ServerCapabilities.watchListMembers),
      isTrue,
    );
    final item = detail.items.single;
    expect(item.id, isPositive);
    expect(item.mediaType, WatchListMediaType.show);
    expect(item.tmdbId, isPositive);
    expect(item.title, 'title-value');
    expect(item.posterUrl, 'poster_url-value');
    expect(item.releaseDate, '2020-01-02');
    expect(item.addedAt, isNotNull);
    expect(item.mediaId, isPositive);
    expect(item.media, isNotNull);
    expect(item.media!.media.id, isPositive);
    // Les catégories et l'ordre choisi à la main (ADR
    // 2026-12-06-fytroz-les-listes-se-rangent-par-categories).
    expect(
      ServerCapabilities.tryParse(_contract('ping'))!
          .supports(ServerCapabilities.watchListSections),
      isTrue,
    );
    expect(item.sectionId, isPositive);
    expect(item.position, isPositive);
    final section = detail.sections.single;
    expect(section.id, isPositive);
    expect(section.name, 'name-value');
    expect(section.position, isPositive);
    final created =
        WatchListSection.fromJson(_contract('watch_list_section'));
    expect(created.id, isPositive);
    expect(created.name, 'name-value');

    final added = WatchListItem.fromJson(_contract('watch_list_item'));
    expect(added.seasonNumber, isPositive);
    expect(added.mediaType, WatchListMediaType.movie);
    expect(added.isOnServer, isTrue);
  });

  test('assistant de liste : accès, proposition, ajout groupé et test', () {
    final access =
        ListAssistantAccess.fromJson(_contract('list_assistant_access'));
    expect(access.available, isTrue);
    expect(access.dailyLimit, isPositive);
    expect(access.remaining, isPositive);

    final answer = ListAssistantAnswer.fromJson(_contract('list_assistant'));
    expect(answer.reply, 'reply-value');
    expect(answer.context, 'context-value');
    expect(answer.unresolved, isPositive);
    expect(answer.remaining, isPositive);
    final section = answer.sections.single;
    expect(section.name, 'name-value');
    final title = section.titles.single;
    expect(title.tmdbId, isPositive);
    expect(title.mediaType, WatchListMediaType.movie);
    expect(title.title, 'title-value');
    expect(title.year, '2020');
    expect(title.posterPath, 'poster_path-value');
    expect(title.isOnServer, isTrue);
    expect(title.inList, isTrue);

    expect(title.seasonNumber, isPositive);
    expect(title.replacesSeries, isTrue);

    final added = WatchListAddition.fromJson(_contract('watch_list_batch'));
    expect(added.itemIds.single, isPositive);
    expect(added.sectionIds.single, isPositive);
    // L'annulation renvoie au serveur ce qu'il a dit avoir remplacé.
    expect(added.replaced.single['tmdb_id'], isPositive);
    expect(added.toJson()['replaced'], added.replaced);

    final season =
        WatchListSeason.listFromJson(_contract('watch_list_seasons')).single;
    expect(season.number, isPositive);
    expect(season.name, 'name-value');
    expect(season.episodeCount, isPositive);
    expect(season.onServer, isTrue);

    final asked =
        WatchListRequestResult.fromJson(_contract('watch_list_request'));
    expect(asked.requested, isPositive);
    expect(asked.alreadyRequested, isPositive);
    expect(asked.available, isPositive);
    expect(asked.failed, isPositive);
    final outcome = asked.items.single;
    expect(outcome.itemId, isPositive);
    expect(outcome.tmdbId, isPositive);
    expect(outcome.isShow, isTrue);
    expect(outcome.title, 'title-value');
    expect(outcome.outcome, WatchListRequestOutcomeKind.failed);
    expect(outcome.error, 'error-value');

    final tested =
        ListAssistantTest.fromJson(_contract('list_assistant_test'));
    expect(tested.ok, isTrue);
    expect(tested.reason, ListAssistantTestReason.ok);
    expect(tested.message, 'message-value');
    expect(tested.models, ['models-value']);
    expect(tested.model, 'model-value');
    expect(tested.detail, 'detail-value');
    expect(tested.saveable, isTrue);

    // L'état en direct des services (ADR
    // 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services). Les
    // énumérations et la date du générateur ne sont pas de vraies valeurs :
    // seuls les champs qui se lisent tels quels sont contrôlés.
    final status =
        ListAssistantStatus.fromJson(_contract('list_assistant_status'));
    expect(status.enabled, isTrue);
    expect(status.active, isNotNull);
    final service = status.services.single;
    expect(service.retryAfter, const Duration(seconds: 1));
    expect(service.requestsToday, 2);
    expect(service.answersTotal, 3);
    expect(service.models.single.model, 'model-value');
    expect(service.models.single.answers, 4);
    // La cause est une énumération : la valeur du générateur se lit comme
    // inconnue, mais se lit.
    expect(service.lastError, ListAssistantFailureCause.unknown);
    expect(service.lastErrorDetail, 'last_error_detail-value');
  });

  test('assistant des demandes : capacité et recommandations', () {
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.assistantRecommendations),
        isTrue);

    final answer =
        RecommendationAnswer.fromJson(_contract('recommendations'));
    expect(answer.reply, 'reply-value');
    expect(answer.context, 'context-value');
    expect(answer.serverOnly, isTrue);
    expect(answer.notOnServer, isPositive);
    expect(answer.unresolved, isPositive);
    expect(answer.alreadySeen, isPositive);
    expect(answer.remaining, isPositive);
    final title = answer.titles.single;
    expect(title.tmdbId, isPositive);
    expect(title.mediaType, WatchListMediaType.movie);
    expect(title.title, 'title-value');
    expect(title.year, '2020');
    expect(title.isOnServer, isTrue);
  });

  test('sagas : capacité, recherche, page et ajouts de l’assistant', () {
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.collections),
        isTrue);

    final match = CollectionMatch.fromJson(Map<String, dynamic>.from(
        ((_contract('collections') as Map)['collections'] as List).single
            as Map));
    expect(match.info.id, isPositive);
    expect(match.info.name, 'name-value');
    expect(match.info.posterUrl, isNotNull);
    expect(match.owned, isPositive);
    expect(match.related, isTrue);

    final saga = CollectionDetails.fromJson(
        Map<String, dynamic>.from(_contract('collection') as Map));
    expect(saga.parts.single.mediaType, MediaType.movie);
    expect(saga.extras.single.name, 'name-value');
    expect(saga.extras.single.titles.single.mediaType, MediaType.show);

    final extras = CollectionExtras.fromJson(
        Map<String, dynamic>.from(_contract('collection_extras') as Map));
    expect(extras.groups.single.titles.single.isOwned, isTrue);
    expect(extras.remaining, isPositive);
  });

  // Ces deux réponses sont lues à la main, sans modèle : la clé est tout le
  // contrat.
  test('progression et jeton de révision', () {
    final progress = _contract('progress');
    expect(progress['current_position_seconds'], isA<int>());
    expect(progress['is_finished'], isA<bool>());

    expect(_contract('progress_revision')['revision'], isA<String>());
  });

  // Les réponses d'OnyxHub que l'app lit, relayées par le serveur (ADR-0075).
  // OnyxHub relit les mêmes fichiers : un format qui change d'un côté casse
  // l'autre test.
  test('OnyxHub : mes demandes et le test de liaison', () {
    final requests = (_contract('onyxhub/my_requests')['requests'] as List)
        .map((e) => MyRequest.fromJson(e as Map<String, dynamic>))
        .toList();
    expect(requests, hasLength(2));
    expect(requests.first.mediaType, RequestMediaType.tv);
    expect(requests.first.seasons, [1, 2]);
    expect(requests.first.status, MyRequestStatus.processing);
    expect(requests.first.progress, 42.5);
    expect(requests.first.requestedAt, isNotNull);
    expect(requests.last.status, MyRequestStatus.available);
    expect(requests.last.progress, isNull);

    final link =
        MediaHubLinkTest.fromJson(_contract('onyxhub/mediahub_link_test'));
    expect(link.ok, isTrue);
    expect(link.message, contains('OnyxHub'));

    final feed = RequestFeed.fromJson(_contract('onyxhub/request_feed'));
    expect(feed.cursor, 42);
    expect(feed.requests.map((e) => e.mediaType),
        [RequestMediaType.movie, RequestMediaType.tv]);
    expect(feed.requests.last.seasons, [1, 2]);
    expect(feed.requests.last.requester, 'hugo');
    expect(feed.requests.first.requestedAt, isNotNull);
  });

  // Ce que le serveur rend à l'app depuis MediaHub (ADR-0089) : des lots de
  // demandes, le flux des nouvelles demandes et les droits du compte.
  test('MediaHub : lots de demandes, flux, droits et test de liaison', () {
    final lot = MyRequest.fromJson(
        (_contract('requests_mine')['requests'] as List).single
            as Map<String, dynamic>);
    expect(lot.requestIds, isNotEmpty);
    expect(lot.mediaType, RequestMediaType.tv);
    expect(lot.status, MyRequestStatus.partial);
    expect(lot.seasonStatuses.single.status, MyRequestStatus.available);
    expect(lot.waitingMessage, isNotNull);
    expect(lot.releaseInReason, isTrue);
    expect(lot.note, isNotNull);
    expect(lot.requester, isNotNull);
    expect(lot.progress, isNotNull);
    // Le parcours du titre : l'étape en cours, son état, son avancement.
    expect(lot.transfer?.step, RequestTransferStep.importing);
    expect(lot.transfer?.state, RequestTransferState.active);
    expect(lot.transfer?.progress, greaterThan(0));
    expect(lot.transfer?.count, greaterThan(0));
    // Ce qui vient d'arriver et le temps mis. Le lot du contrat a tous ses
    // champs remplis ; le serveur ne le rend que sur un lot disponible.
    expect(lot.arrived?.count, greaterThan(0));
    expect(lot.arrived?.recap.waitSeconds, greaterThan(0));
    expect(lot.arrived?.recap.downloadSeconds, greaterThan(0));
    expect(lot.arrived?.recap.importSeconds, greaterThan(0));
    expect(lot.arrived?.recap.transferSeconds, greaterThan(0));
    expect(lot.arrived?.recap.totalSeconds, greaterThan(0));

    final feed = RequestFeed.fromJson(_contract('requests_feed'));
    expect(feed.requests.single.mediaType, RequestMediaType.tv);
    expect(feed.requests.single.requester, isNotEmpty);

    expect(
        Permissions.fromJson(_contract('account_defaults')['permissions']
                as Map<String, dynamic>)
            .isAdmin,
        isTrue);

    final phone = ResetPhone.fromJson(
        ((_contract('password_reset_phones') as Map)['phones'] as List).single
            as Map<String, dynamic>);
    expect([phone.id, phone.name, phone.client], everyElement(isNotEmpty));
    expect(phone.signedOutAt, isNotNull);
    final reset = PasswordResetTicket.fromJson(_contract('password_reset_ticket'));
    expect(reset.token, isNotEmpty);
    expect(reset.sent, greaterThan(0));

    final push = PushOffer.tryParse(_contract('push_key'))!;
    expect(push.publicKey, isNotEmpty);
    expect(push.followsAccount, isTrue);
    expect(push.kinds, {
      PushOffer.newRequest,
      PushOffer.requestUpdate,
      PushOffer.tonightIdea,
    });

    final access = RequestAccess.fromJson(_contract('requests_access'));
    expect(access.service, 'mediahub');
    expect(access.linked, isTrue);
    expect(access.requestsByName, isTrue);
    expect(access.canModerate && access.canReadAll && access.canDelete, isTrue);
    expect(access.canInteractiveSearch, isTrue);
    expect(access.canRetryImport, isTrue);
    expect(access.seasonChoice, isTrue);

    // La recherche interactive (ADR-0098).
    final releases = (_contract('request_releases')['releases'] as List)
        .map(
            (e) => RequestRelease.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    expect(releases, isNotEmpty);
    expect(releases.first.title, isNotEmpty);
    expect(releases.first.size, greaterThan(0));
    expect(releases.first.seeders, isNotNull);
    expect(releases.first.isDownloadable, isTrue);

    final link = MediaHubLinkTest.fromJson(_contract('mediahub_link_test'));
    expect(link.ok, isTrue);
    expect(link.notes, isNotEmpty);

    // Ouvrir MediaHub déjà connecté (ADR-0090).
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.mediaHubSso),
        isTrue);
    final ticket = MediaHubTicket.fromJson(_contract('mediahub_sso'));
    expect(ticket.url, isNotEmpty);
    expect(ticket.expiresIn, greaterThan(0));
  });

  // Le suivi d'un titre : chaque release sur son parcours, avec tout ce que
  // sorraa en sait, puis le résumé des compagnons qui ne détaillent pas.
  test('suivi d’une demande : chaque release, puis le résumé', () {
    final progress = RequestProgress.fromJson(_contract('requests_progress'));

    final transfer = progress.transfers.single;
    expect(transfer.id, greaterThan(0));
    expect(transfer.releaseName, 'releaseName-value');
    expect(transfer.season, greaterThan(0));
    expect(transfer.episode, greaterThan(0));
    expect(transfer.stage, 'importing');
    expect(transfer.step, RequestTransferStep.importing);
    expect(transfer.state, RequestTransferState.active);
    expect(transfer.progress, greaterThan(0));
    expect(transfer.message, 'message-value');

    final download = transfer.download;
    expect(download.progress, greaterThan(0));
    expect(download.size, greaterThan(0));
    expect(download.sizeLeft, greaterThan(0));
    expect(download.speed, greaterThan(0));
    expect(download.etaSeconds, greaterThan(0));
    expect(download.client, 'client-value');
    expect(download.clientDetail, 'clientDetail-value');
    expect(download.indexer, 'indexer-value');
    expect(download.protocol, 'protocol-value');
    expect(download.seeds, greaterThan(0));
    expect(download.swarmSeeds, greaterThan(0));
    expect(download.peers, greaterThan(0));
    expect(download.availability, greaterThan(0));

    final job = transfer.importJob!;
    expect(job.state, 'running');
    expect(job.step, 'copying');
    expect(job.progress, greaterThan(0));
    expect(job.files, greaterThan(0));
    expect(job.filesDone, greaterThan(0));
    expect(job.bytes, greaterThan(0));
    expect(job.bytesDone, greaterThan(0));
    expect(job.current, 'current-value');
    expect(job.currentProgress, greaterThan(0));
    expect(job.speed, greaterThan(0));
    expect(job.etaSeconds, greaterThan(0));
    expect(job.idleSeconds, greaterThan(0));
    expect(job.attempts, greaterThan(0));
    expect(job.lastError, 'lastError-value');
    expect(job.failure, 'failure-value');

    // Ce qui est arrivé depuis peu, avec le temps mis à chaque étape.
    final finished = progress.finished.single;
    expect(finished.id, greaterThan(0));
    expect(finished.releaseName, 'releaseName-value');
    expect(finished.season, greaterThan(0));
    expect(finished.episode, greaterThan(0));
    expect(finished.size, greaterThan(0));
    expect(finished.files, greaterThan(0));
    expect(finished.client, 'client-value');
    expect(finished.indexer, 'indexer-value');
    expect(finished.protocol, 'protocol-value');
    expect(finished.recap.waitSeconds, greaterThan(0));
    expect(finished.recap.downloadSeconds, greaterThan(0));
    expect(finished.recap.importSeconds, greaterThan(0));
    expect(finished.recap.transferSeconds, greaterThan(0));
    expect(finished.recap.totalSeconds, greaterThan(0));

    final summary = progress.download!;
    expect(summary.progress, greaterThan(0));
    expect(summary.timeLeft, 'timeleft-value');
    expect(summary.speed, 'speed-value');
    expect(summary.size, 'size-value');
    expect(summary.sizeLeft, 'sizeLeft-value');
    expect(summary.releaseTitle, 'releaseTitle-value');

    final imported = progress.imports.single;
    expect(imported.releaseName, 'releaseName-value');
    expect(imported.progress, greaterThan(0));
    expect(imported.files, greaterThan(0));
    expect(imported.filesDone, greaterThan(0));
    expect(imported.size, 'size-value');
    expect(imported.sizeDone, 'sizeDone-value');
    expect(imported.sizeLeft, 'sizeLeft-value');
    expect(imported.current, 'current-value');
    expect(imported.failed, isTrue);
    expect(imported.message, 'message-value');
  });

  test('invitations à regarder ensemble, et qui inviter (ADR-0148)', () {
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.watchPartyInvites),
        isTrue);

    final box = WatchPartyInvites.fromJson(_contract('watch_party_invites'));
    expect(box.version, greaterThan(0));
    final invite = box.invites.single;
    expect(invite.id, isNotEmpty);
    expect(invite.code, isNotEmpty);
    expect(invite.from, isNotEmpty);
    expect(invite.mediaId, greaterThan(0));
    expect(invite.media, isNotNull,
        reason: 'la carte montre le titre et l’affiche de la séance');
    expect(invite.expiresIn, greaterThan(Duration.zero));

    final people = (_contract('watch_party_invitees')['invitees'] as List)
        .cast<Map<String, dynamic>>()
        .map(WatchPartyInvitee.fromJson)
        .toList();
    expect(people.single.userId, greaterThan(0));
    expect(people.single.username, isNotEmpty);
    expect(people.single.avatar, isNotEmpty);
    expect(WatchPartyInviteStatus.parse('pending'),
        WatchPartyInviteStatus.pending);
    expect(WatchPartyInviteStatus.parse('declined'),
        WatchPartyInviteStatus.declined);
    expect(WatchPartyInviteStatus.parse(''), WatchPartyInviteStatus.none);
  });

  test('envoyer sur un appareil : les appareils et leur boîte d’ordres', () {
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.remoteControl),
        isTrue);

    final device = RemoteDevice.fromJson(
        (_contract('remote_devices')['devices'] as List).single
            as Map<String, dynamic>);
    expect(device.id, greaterThan(0));
    expect(device.name, isNotEmpty);
    expect(device.client, isNotEmpty);
    expect(device.reachable, isTrue);
    expect(device.child?.username, 'username-value');
    final playing = device.playing!;
    expect(playing.mediaId, greaterThan(0));
    expect(playing.title, isNotEmpty);
    expect(playing.subtitle, isNotEmpty);
    expect(playing.showTitle, isNotEmpty);
    expect(playing.posterUrl, isNotEmpty);
    expect(playing.position, greaterThan(Duration.zero));
    expect(playing.duration, greaterThan(Duration.zero));
    expect(playing.paused, isTrue);

    final command = RemoteCommand.fromJson(
        (_contract('remote_inbox')['commands'] as List).single
            as Map<String, dynamic>);
    expect(command.seq, greaterThan(0));
    expect(command.mediaId, greaterThan(0));
    expect(command.position, greaterThan(Duration.zero));
    expect(command.from, isNotEmpty);
    expect(command.media, isNotNull,
        reason: 'l’appareil ouvre son lecteur sans autre aller-retour');
    expect(command.fromStart, isTrue);
    expect(command.delta, greaterThan(Duration.zero));
    expect(command.track, isNotEmpty);
    expect(command.prompt, RemotePrompt.nextUp);
    expect(command.setting, RemoteSettingKey.quality);
    expect(command.accept, isTrue);
    expect(device.otherProfile, isTrue);
  });

  test('la télécommande : l’état publié par l’appareil', () {
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.remoteState),
        isTrue);

    final update = RemoteStateUpdate.fromJson(_contract('remote_state'));
    expect(update.version, greaterThan(0));
    expect(update.reachable, isTrue);
    expect(update.otherProfile, isTrue);
    expect(update.age, greaterThan(Duration.zero));
    final state = update.state!;
    expect(state.playback, RemotePlayerPhase.playing);
    final media = state.media!;
    expect(media.id, greaterThan(0));
    expect(media.title, isNotEmpty);
    expect(media.showTitle, isNotEmpty);
    expect(media.season, greaterThan(0));
    expect(media.episode, greaterThan(0));
    expect(media.posterUrl, isNotEmpty);
    expect(media.backdropUrl, isNotEmpty);
    expect(state.position, greaterThan(Duration.zero));
    expect(state.duration, greaterThan(Duration.zero));
    expect(state.rate, greaterThan(0));
    expect(state.skipIntro, isTrue);
    expect(state.nextEpisode!.id, greaterThan(0));
    expect(state.nextEpisode!.title, isNotEmpty);
    expect(state.previousEpisode!.id, greaterThan(0));
    expect(state.audio.single.id, isNotEmpty);
    expect(state.audio.single.label, isNotEmpty);
    expect(state.audio.single.selected, isTrue);
    expect(state.subtitles.single.id, isNotEmpty);
    expect(state.prompt, RemotePrompt.nextUp);
    expect(state.promptSeconds, greaterThan(0));
    final quality = state.setting(RemoteSettingKey.quality)!;
    expect(quality.choices.single.id, isNotEmpty);
    expect(quality.choices.single.detail, isNotEmpty);
    expect(quality.selected, isNotNull);

    // Ce que la télé publie, le serveur le relit : mêmes clés dans les deux
    // sens.
    final again = RemotePlayerState.fromJson(state.toJson());
    expect(again.toJson(), state.toJson());
  });

  test('le calendrier « À venir » : sorties et séries suivies', () {
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.calendar),
        isTrue);

    final feed = CalendarFeed.fromJson(_contract('calendar'));
    expect(feed.from, '2026-11-01');
    expect(feed.today, '2026-11-27');
    final entry = feed.entries.single;
    expect(entry.id, isNotEmpty);
    expect(entry.kind, 'show');
    expect(entry.source, 'watching');
    expect(entry.tmdbId, greaterThan(0));
    expect(entry.mediaId, greaterThan(0));
    expect(entry.episodeMediaId, greaterThan(0));
    expect(entry.title, isNotEmpty);
    expect(entry.airDate, '2026-11-27');
    expect(entry.seasonNumber, greaterThan(0));
    expect(entry.episodeNumber, greaterThan(0));
    expect(entry.episodeName, isNotEmpty);
    expect(entry.episodeType, 'finale');
    expect(entry.posterUrl, isNotEmpty);
    expect(entry.backdropUrl, isNotEmpty);
    expect(entry.stillUrl, isNotEmpty);
    expect(entry.ready, isTrue);

    final show = feed.followed.single;
    expect(show.tmdbId, greaterThan(0));
    expect(show.mediaId, greaterThan(0));
    expect(show.title, isNotEmpty);
    expect(show.source, 'followed');
    expect(show.posterUrl, isNotEmpty);
    expect(show.nextAirDate, '2026-12-04');
    expect(show.nextSeason, greaterThan(0));
    expect(show.nextEpisode, greaterThan(0));
  });

  test('le profil enfant : le compte, l’âge d’un titre et le ticket', () {
    final user = User.fromJson(_contract('user'));
    expect(user.username, 'username-value');
    expect(user.profileLocked, isTrue);
    expect(user.supportsChildMode, isTrue);
    expect(user.childMaxAge, greaterThan(0));
    expect(user.supportsGuardians, isTrue);
    expect(user.guardians.single.username, 'username-value');
    expect(user.children.single.id, greaterThan(0));
    expect(user.childSelectionOnly, isTrue);
    expect(user.supportsChildPage, isTrue);
    expect(user.supportsTonightChoice, isTrue);
    expect(user.tonightOff, TonightOff.admin);

    final title = TitleChildren.fromJson(_contract('title_children'));
    expect(title.age, greaterThan(0));
    expect(title.children.single.username, 'username-value');
    expect(title.children.single.added, isTrue);
    expect(title.children.single.visible, isTrue);
    expect(title.children.single.hidden, isTrue);
    expect(title.children.single.selectionOnly, isTrue);
    expect(title.children.single.canHide, isTrue);

    final age = TitleAge.fromJson(_contract('title_age'));
    expect(age.tmdbAge, greaterThan(0));
    expect(age.manualAge, greaterThan(0));

    // Lu par openPlaybackAccess, sans modèle à lui.
    expect(_contract('playback_ticket')['min_age'], isA<int>());
    expect(_contract('playback_ticket')['added_for'], everyElement(isA<int>()));
    expect(
        _contract('playback_ticket')['hidden_for'], everyElement(isA<int>()));
  });

  test('l’historique des lectures, ses filtres et les chiffres d’un titre', () {
    // Une liste nue, là où les autres réponses sont des objets.
    final plays = jsonDecode(File('../contract/history.json')
        .readAsStringSync()) as List<dynamic>;
    final entry =
        PlaybackHistoryEntry.fromJson(plays.single as Map<String, dynamic>);
    expect(entry.showId, greaterThan(0));
    expect(entry.titleId, entry.showId);
    expect(entry.stillUrl, 'still_url-value');
    expect(entry.active, isTrue);
    expect(entry.hasError, isTrue);
    expect(entry.bufferingEvents, greaterThan(0));

    // Un serveur d'avant ne dit rien de tout cela.
    final legacy = PlaybackHistoryEntry.fromJson({'id': 1, 'title': 'Dune'});
    expect(legacy.active, isFalse);
    expect(legacy.hasIssue, isFalse);
    expect(legacy.bufferingEvents, isNull);

    final facets = HistoryFacets.fromJson(_contract('history_filters'));
    expect(facets.devices, ['devices-value']);
    expect(facets.issues, greaterThan(0));

    final title = HistoryTitleStats.fromJson(_contract('history_title'));
    expect(title.users, greaterThan(0));
    expect(title.plays, greaterThan(0));
    expect(title.watchedSeconds, greaterThan(0));

    expect(_contract('ping')['capabilities'],
        contains(ServerCapabilities.historyDetails));
  });

  test('la page d’un enfant et son temps d’écran', () {
    final page = ChildPage.fromJson(_contract('child_page'));
    expect(page.id, greaterThan(0));
    expect(page.username, 'username-value');
    expect(page.avatar, 'avatar-value');
    expect(page.maxAge, greaterThan(0));
    expect(page.selectionOnly, isTrue);
    expect(page.guardians, hasLength(1));
    final title = page.titles.single;
    expect(title.media.title, 'title-value');
    expect(title.hidden, isTrue);
    expect(title.by, 'by-value');
    expect(title.age, greaterThan(0));
    expect(page.history, hasLength(1));

    for (final time in [
      page.screenTime,
      ScreenTime.fromJson(_contract('screen_time')),
    ]) {
      expect(time.rules.weekMinutes, greaterThan(0));
      expect(time.rules.days.single.minutes, greaterThan(0));
      expect(time.rules.days.single.bedtime, 'bedtime-value');
      expect(time.over, isNotNull);
      expect(time.remaining, isNotNull);
      expect(time.watchedToday.inSeconds, greaterThan(0));
      expect(time.watchedWeek.inSeconds, greaterThan(0));
      expect(time.today.minutes, greaterThan(0));
      expect(time.freeUntil, isNotNull);
      expect(time.resumesAt, isNotNull);
      expect(time.serverTime, 'server_time-value');
      // Ce que l'app renvoie a les mêmes clés que ce que le serveur écrit.
      expect(time.rules.toJson().keys,
          (_contract('screen_time')['rules'] as Map).keys);
      expect((time.rules.toJson()['days'] as List).single.keys,
          {'minutes', 'bedtime'});
    }
  });

  test('une idée pour ce soir, et le soir sans idée', () {
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.tonight),
        isTrue);
    final idea = TonightIdea.listFromResponse(_contract('tonight')).single;
    expect(idea.media.id, greaterThan(0));
    expect(idea.media.type, MediaType.movie);
    expect(idea.media.versions, isNotEmpty);
    expect(idea.genreIds, [53]);
    expect(idea.because, isNotEmpty);
    final evening = TonightAnswer.fromJson(_contract('tonight'));
    expect(evening.ideas, hasLength(1));
    expect(evening.off, isNull);
    expect(evening.canTurnOff, isTrue);
    final none = TonightAnswer.fromJson(_contract('tonight_none'));
    expect(none.ideas, isEmpty);
    expect(none.off, TonightOff.self);
    expect(
        TonightAnswer.fromJson(_contract('tonight')..remove('off')).canTurnOff,
        isFalse);
    // Un serveur d'avant n'a que « idea ».
    final old = _contract('tonight')..remove('ideas');
    expect(TonightIdea.listFromResponse(old).single.because, 'because-value');
  });

  test('le Rétro : l’état de l’accueil et le Rétro complet', () {
    expect(
        ServerCapabilities.tryParse(_contract('ping'))!
            .supports(ServerCapabilities.retro),
        isTrue);

    final status = RetroStatus.fromJson(_contract('retro_status'));
    expect(status.year, greaterThan(0));
    expect(status.open && status.eligible && status.seen, isTrue);
    expect(status.endsAt, isNull,
        reason: 'le générateur écrit un texte, pas une date : la clé est lue');

    final report = RetroReport.fromJson(_contract('retro_report'));
    expect(report.eligible, isTrue);
    expect(report.watchedSeconds, greaterThan(0));
    expect(report.plays, greaterThan(0));
    expect(report.titles, greaterThan(0));
    expect(report.movieSeconds, greaterThan(0));
    final top = report.top.single;
    expect(top.mediaId, greaterThan(0));
    expect(top.title, 'title-value');
    expect(top.posterUrl, 'poster_url-value');
    expect(top.watchedSeconds, greaterThan(0));
    expect(top.episodes, greaterThan(0));
    expect(top.times, greaterThan(0));
    expect(report.months.first, greaterThan(0));
    expect(report.hours.first, greaterThan(0));
    expect(report.weekdays.first, greaterThan(0));
    expect(report.marathon?.title, 'title-value');
    expect(report.marathon?.episodes, greaterThan(0));
    expect(report.firstPlay, isNull,
        reason:
            'at n’est pas une date dans le contrat : la séance est écartée');
    expect(report.devices.single.label, 'label-value');
    expect(report.directPercent, greaterThan(0));
    expect(report.server.members, greaterThan(0));
    expect(report.server.watchedSeconds, greaterThan(0));
    expect(report.server.rank, greaterThan(0));
    expect(report.server.topTitle, 'top_title-value');
    expect(report.server.topTitleViewers, greaterThan(0));
  });

  test('« Mes stats » et le détail par séance', () {
    final stats = PlaybackStats.fromJson(_contract('my_stats'));
    final personal = stats.personal!;
    expect(personal.allTime, isTrue);
    expect(personal.streakBest, greaterThan(0));
    final sessions = personal.sessions!;
    final title = sessions.titles.single;
    expect(title.id, greaterThan(0));
    expect(title.title, 'title-value');
    expect(title.isMovie, isTrue);
    expect(title.posterUrl, 'poster_url-value');
    expect(title.year, greaterThan(0));
    expect(title.genres.single, greaterThan(0));
    expect(title.episodesSeen, greaterThan(0));
    expect(title.episodesTotal, greaterThan(0));
    expect(title.percent, greaterThan(0));
    expect(sessions.devices.single.name, 'name-value');
    expect(sessions.devices.single.client, 'client-value');
    final play = sessions.plays.single;
    expect(play.media, greaterThan(0));
    expect(play.at, DateTime.utc(2026, 1, 2, 21, 14, 5));
    expect(play.watchedSeconds, greaterThan(0));
  });
}
