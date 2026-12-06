import 'package:flutter/gestures.dart' show kSecondaryButton;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/watch_list.dart';
import 'package:onyx/providers/home_provider.dart';
import 'package:onyx/providers/library_provider.dart';
import 'package:onyx/providers/watch_lists_provider.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/tv_ui_scale.dart';
import 'package:onyx/widgets/global/media_card.dart';
import 'package:onyx/widgets/global/poster_flip/poster_flip_back.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tv_nav_harness.dart';

/// Le menu d'une affiche de la bibliothèque : clic droit, appui long ou
/// touche menu la retournent comme une carte « Reprendre », et son dos porte
/// lecture, fiche, listes et vu.

WatchList _list({required bool contains}) => WatchList.fromJson({
      'id': 1,
      'kind': 'watch_later',
      'name': 'À regarder plus tard',
      'description': '',
      'is_shared': false,
      'is_mine': true,
      'owner': {'id': 1, 'username': 'alice'},
      'item_count': contains ? 1 : 0,
      'posters': <String>[],
      'contains_item_id': contains ? 41 : 0,
    });

class _Api extends ApiClient {
  _Api({this.inList = false});

  final bool inList;
  final watchedCalls = <String>[];

  @override
  Future<WatchListsOverview> getWatchLists({ListableTitle? containing}) async =>
      WatchListsOverview(mine: [_list(contains: inList)], shared: const []);

  @override
  Future<ShowResumeResponse> getShowResumeEpisode(int showId) async =>
      ShowResumeResponse(hasEpisode: true, seasonId: 72, episode: _episode(21));

  @override
  Future<List<Media>> getShowSeasons(int showId) async => [
        Media.fromJson({'id': 71, 'type': 'season', 'title': 'Saison 1'}),
        Media.fromJson({'id': 72, 'type': 'season', 'title': 'Saison 2'}),
      ];

  @override
  Future<List<HomeMediaItem>> getSeasonEpisodes(int seasonId,
          {bool includeMissing = false}) async =>
      seasonId == 71 ? [_episode(11), _episode(12)] : [_episode(21)];

  @override
  Future<Map<String, dynamic>> setMediaWatched(
      int mediaId, bool watched) async {
    watchedCalls.add('$mediaId:$watched');
    return {'is_finished': watched, 'current_position_seconds': 0};
  }

  @override
  Future<Map<int, Map<String, dynamic>>> setMediasWatched(
      List<int> mediaIds, bool watched) async {
    watchedCalls.add('${mediaIds.join(',')}:$watched');
    return {
      for (final id in mediaIds)
        id: {'media_id': id, 'is_finished': watched},
    };
  }

  @override
  Future<List<Media>> getShows() async => const [];

  @override
  Future<HomeResponse> getHome() async => throw StateError('pas d’accueil ici');
}

HomeMediaItem _episode(int id) => HomeMediaItem.fromJson({
      'id': id,
      'type': 'episode',
      'title': 'Romulus',
      'file_path': '/tv/s02e01.mkv',
      'season_number': 2,
      'episode_number': 1,
      'duration': 3600,
      'current_position_seconds': 480,
      'is_finished': false,
      'created_at': '2026-09-30T10:00:00Z',
    });

final _movie = HomeMediaItem.fromJson({
  'id': 42,
  'type': 'movie',
  'title': 'Le film',
  'release_date': '2024-02-28',
  'duration': 6000,
  'current_position_seconds': 600,
  'is_finished': false,
  'created_at': '2026-09-30T10:00:00Z',
});

final _show = Media.fromJson({
  'id': 7,
  'type': 'show',
  'title': 'La série',
  'release_date': '2022-07-01',
  'available_episode_count': 3,
  'watched_episode_count': 2,
  'created_at': '2026-09-30T10:00:00Z',
});

Widget _providers(_Api api, Widget child) => MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider(
            create: (_) => WatchListsProvider(api)..debugMarkSupported()),
        ChangeNotifierProvider(create: (_) => HomeProvider(api)),
        ChangeNotifierProvider(create: (_) => LibraryProvider(api)),
      ],
      child: child,
    );

Widget _card(Media media, {HomeMediaItem? item, double width = 176}) => Center(
      child: SizedBox(
        width: width,
        height: width * 1.5,
        child: MediaCard(media: media, item: item, autofocus: true),
      ),
    );

Future<void> _pumpDesktop(WidgetTester tester, _Api api, Widget card) =>
    tester.pumpWidget(
        _providers(api, MaterialApp(home: Scaffold(body: card))));

Future<void> _rightClick(WidgetTester tester) async {
  await tester.tap(find.byType(MediaCard), buttons: kSecondaryButton);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

Future<void> _choose(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('le clic droit retourne l’affiche d’un film en cours',
      (tester) async {
    final api = _Api();
    await _pumpDesktop(tester, api, _card(_movie.media, item: _movie));
    await _rightClick(tester);

    // Le titre se lit au dos, comme sous le survol de l'affiche.
    expect(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is PosterFlipBack),
        matching: find.text('Le film'),
      ),
      findsOneWidget,
    );
    expect(find.text('1h 30min restantes'), findsOneWidget);
    expect(find.text('Reprendre'), findsOneWidget);
    expect(find.text("Aller à l'affiche"), findsOneWidget);
    expect(find.text('Ajouter à une liste'), findsOneWidget);
    expect(find.text('Marquer comme vu'), findsOneWidget);
  });

  testWidgets('« Marquer comme vu » le dit au serveur et referme le dos',
      (tester) async {
    final api = _Api();
    await _pumpDesktop(tester, api, _card(_movie.media, item: _movie));
    await _rightClick(tester);
    await _choose(tester, 'Marquer comme vu');

    expect(api.watchedCalls, ['42:true']);
    expect(find.byWidgetPredicate((w) => w is PosterFlipBack), findsNothing);
  });

  testWidgets('un titre déjà rangé le dit : « Dans vos listes »',
      (tester) async {
    await _pumpDesktop(
        tester, _Api(inList: true), _card(_movie.media, item: _movie));
    await _rightClick(tester);

    expect(find.text('Dans vos listes'), findsOneWidget);
    expect(find.text('Ajouter à une liste'), findsNothing);
  });

  testWidgets('une série dit l’épisode à reprendre, et se marque en entier',
      (tester) async {
    final api = _Api();
    await _pumpDesktop(tester, api, _card(_show));
    await _rightClick(tester);

    expect(find.text('Reprendre'), findsOneWidget);
    expect(find.text('S2 · E1 · Romulus · 52min restantes'), findsOneWidget);
    expect(find.text('Marquer comme vue'), findsOneWidget);

    await _choose(tester, 'Marquer comme vue');
    expect(api.watchedCalls, ['11,12,21:true']);
  });

  testWidgets('une petite affiche a un dos à la taille de « Reprendre »',
      (tester) async {
    await _pumpDesktop(
        tester, _Api(), _card(_movie.media, item: _movie, width: 110));
    final poster = tester.getRect(find.byType(MediaCard));
    await _rightClick(tester);

    final back =
        tester.getRect(find.byWidgetPredicate((w) => w is PosterFlipBack));
    expect(back.width, closeTo(176 * 1.18, 1));
    expect(back.height, closeTo(264 * 1.18, 1));
    expect((back.center - poster.center).distance, lessThan(2));
    expect(tester.takeException(), isNull);
  });

  TvNavHarness.forEachEngine((engine) {
    testWidgets('la touche menu de la télécommande ouvre le dos',
        (tester) async {
      await TvNavHarness.pump(
        tester,
        TvUiScale(child: Scaffold(body: _card(_movie.media, item: _movie))),
        engine: engine,
        around: (app) => _providers(_Api(), app),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await TvNavHarness.settle(tester);

      expect(find.text('Reprendre'), findsOneWidget);
      expect(find.text('Marquer comme vu'), findsOneWidget);
      // Un téléviseur ne télécharge pas, et n'a pas de bouton retour à viser.
      expect(find.textContaining('Télécharger'), findsNothing);
      expect(find.byTooltip('Retour'), findsNothing);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<MediaCard>(),
        isNull,
        reason: 'la télécommande doit être dans le menu, pas sous lui',
      );
    });
  });
}
