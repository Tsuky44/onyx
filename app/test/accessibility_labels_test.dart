import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:onyx/models/device_pairing.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/watch_list.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/calendar_provider.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/providers/watch_lists_provider.dart';
import 'package:onyx/screens/auth/login_screen.dart';
import 'package:onyx/screens/calendar/calendar_screen.dart';
import 'package:onyx/screens/library/movie_detail_screen.dart';
import 'package:onyx/screens/lists/list_detail_screen.dart';
import 'package:onyx/screens/lists/lists_screen.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/download_manager.dart';
import 'package:onyx/services/media_details_cache.dart';
import 'package:onyx/services/media_tracks_cache.dart';
import 'package:onyx/widgets/global/continue_watching_card.dart';
import 'package:onyx/widgets/global/poster_card.dart';

import 'onyx_controls_layer_test.dart' show pumpChrome;

class _Api extends ApiClient {
  @override
  Future<({bool required, bool codeRequired})> getSetupState() async =>
      (required: false, codeRequired: false);

  @override
  Future<DevicePairing> startDevicePairing(
          {required String deviceName}) async =>
      throw Exception('hors ligne');

  @override
  Future<MediaDetails> getMediaDetails(int mediaId) async =>
      MediaDetails.fromJson({'id': mediaId, 'type': 'movie', 'title': 'Film'});

  @override
  Future<MediaTracks> getMediaTracks(int mediaId) async =>
      MediaTracks.fromJson({});

  @override
  Future<Map<String, dynamic>> getProgress(int mediaId) async =>
      {'current_position_seconds': 600, 'is_finished': false};

  static Map<String, dynamic> _list(int id, String kind, {bool mine = true}) =>
      {
        'id': id,
        'kind': kind,
        'name': 'Recos',
        'description': 'Pour le week-end',
        'is_shared': !mine,
        'is_mine': mine,
        'owner': {'id': mine ? 1 : 2, 'username': mine ? 'mathis' : 'bob'},
        'item_count': 1,
        'posters': const <String>[],
      };

  @override
  Future<bool> supportsWatchLists() async => true;

  @override
  Future<bool> supportsWatchListMembers() async => true;

  @override
  Future<bool> supportsWatchListMemberRoles() async => true;

  @override
  Future<bool> supportsWatchListSections() async => true;

  @override
  Future<bool> supportsWatchListSeasons() async => true;

  @override
  Future<bool> supportsListAssistant() async => false;

  @override
  Future<WatchListsOverview> getWatchLists({ListableTitle? containing}) async =>
      WatchListsOverview.fromJson({
        'mine': [_list(1, 'watch_later'), _list(2, 'custom')],
        'shared': [_list(3, 'custom', mine: false)],
      });

  @override
  Future<CalendarFeed?> getCalendar({
    required DateTime from,
    required DateTime to,
    required DateTime today,
  }) async =>
      CalendarFeed.fromJson({
        'from': '2026-11-01',
        'to': '2027-05-01',
        'today': '2026-11-27',
        'entries': [
          {
            'id': 'tv:1:s2e9',
            'kind': 'show',
            'source': 'watching',
            'tmdb_id': 1,
            'media_id': 51,
            'episode_media_id': 901,
            'title': 'Les Veilleurs',
            'air_date': '2026-11-27',
            'season_number': 2,
            'episode_number': 9,
            'episode_name': 'Le signal',
            'episode_type': '',
            'release_type': '',
            'poster_url': '',
            'still_url': '',
            'ready': true,
          },
          {
            'id': 'tv:2:s3e1',
            'kind': 'show',
            'source': 'request',
            'tmdb_id': 2,
            'media_id': 0,
            'episode_media_id': 0,
            'title': 'Cendres',
            'air_date': '2026-11-29',
            'season_number': 3,
            'episode_number': 1,
            'episode_name': 'Ce qui reste',
            'episode_type': 'premiere',
            'release_type': '',
            'poster_url': '',
            'still_url': '',
            'ready': false,
          },
        ],
        'followed': const [],
      });

  @override
  Future<WatchListDetail> getWatchList(int id) async =>
      WatchListDetail.fromJson({
        ..._list(id, 'custom'),
        'items': [
          {
            'id': 7,
            'media_type': 'movie',
            'tmdb_id': 603,
            'title': 'The Matrix',
            'poster_url': '',
            'release_date': '1999-03-31',
            'media_id': 0,
            'section_id': 4,
            'position': 1,
          },
        ],
        // Une catégorie : son en-tête, qui la replie, porte un nom lui aussi.
        'sections': [
          {'id': 4, 'name': 'Trilogie', 'position': 1},
        ],
      });
}

class _Auth extends AuthProvider {
  _Auth(super.api);

  @override
  User? get currentUser =>
      User(id: 1, username: 'mathis', permissions: Permissions.all);

  @override
  Permissions get permissions => Permissions.all;
}

/// Un lecteur d'écran (TalkBack, VoiceOver) ne lit pas une icône : il lit le
/// nom qu'on lui a donné, ou « bouton » tout court. Ces tests montent les
/// écrans que tout le monde traverse et demandent à Flutter si chaque cible
/// cliquable a un nom. Voir ADR-0054.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    MediaDetailsCache.clear();
    MediaTracksCache.clear();
  });

  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
  }

  Future<void> expectEveryTargetNamed(WidgetTester tester) =>
      expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

  testWidgets('chaque commande du lecteur a un nom', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpChrome(
      tester,
      width: 1280,
      onSkipNext: () {},
      onSkipPrevious: () {},
      onOpenEpisodes: () {},
      onSkipIntro: () {},
      onLockScreen: () {},
      brightness: 0.5,
    );
    await tester.pump(const Duration(milliseconds: 400));

    await expectEveryTargetNamed(tester);
    handle.dispose();
  });

  testWidgets('chaque commande du lecteur a un nom, sur un téléphone',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pumpChrome(
      tester,
      width: 800,
      height: 380,
      showVolume: false,
      onSkipNext: () {},
      onOpenEpisodes: () {},
      onLockScreen: () {},
      brightness: 0.5,
    );
    await tester.pump(const Duration(milliseconds: 400));

    await expectEveryTargetNamed(tester);
    handle.dispose();
  });

  testWidgets('une affiche de la médiathèque porte le titre du média',
      (tester) async {
    final handle = tester.ensureSemantics();
    phone(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 140,
            child: PosterCard(
              posterUrl: null,
              title: 'Dune',
              subtitle: '2021',
              onTap: () {},
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));

    await expectEveryTargetNamed(tester);
    expect(find.bySemanticsLabel(RegExp('Dune')), findsWidgets);
    handle.dispose();
  });

  testWidgets('la carte « À reprendre » nomme ses deux gestes', (tester) async {
    final handle = tester.ensureSemantics();
    phone(tester);
    final item = HomeMediaItem.fromJson({
      'id': 42,
      'type': 'movie',
      'title': 'Le film',
      'duration': 6000,
      'current_position_seconds': 600,
      'is_finished': false,
      'created_at': '2026-09-30T10:00:00Z',
    });
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: _Api(),
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: ContinueWatchingCard(
              item: item,
              onTap: (_) {},
              onTitleTap: (_) {},
              onMarkAsWatched: (_) async {},
              onRemoveFromRow: (_) async {},
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));

    await expectEveryTargetNamed(tester);
    handle.dispose();
  });

  testWidgets('l’écran de connexion nomme chaque bouton', (tester) async {
    final handle = tester.ensureSemantics();
    final api = _Api();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider(create: (_) => AuthProvider(api)),
      ],
      child: const MaterialApp(home: LoginScreen()),
    ));
    await tester.pump(const Duration(milliseconds: 400));

    await expectEveryTargetNamed(tester);
    handle.dispose();
  });

  for (final (name, size) in [
    ('sur un téléphone', const Size(390, 844)),
    ('sur un écran large', const Size(1400, 900)),
  ]) {
    testWidgets('la fiche d’un film nomme chaque action, $name',
        (tester) async {
      final handle = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final api = _Api();
      final auth = _Auth(api);
      addTearDown(auth.dispose);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          Provider<ApiClient>.value(value: api),
          // Le serveur tient des listes : le signet de la fiche est dessiné,
          // et doit porter son nom.
          ChangeNotifierProvider(
              create: (_) => WatchListsProvider(api)..debugMarkSupported()),
          ChangeNotifierProvider<DownloadManager>.value(
              value: DownloadManager.instance),
        ],
        child: MaterialApp(
          home: MovieDetailScreen(
            movie: Media(
              id: 1,
              type: MediaType.movie,
              title: 'Film',
              duration: 7200,
              createdAt: DateTime(2026),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await expectEveryTargetNamed(tester);
      handle.dispose();
    });
  }
  // Les listes (ADR-0070) : l'onglet, puis une liste ouverte par son
  // propriétaire, avec ses boutons de modification.
  for (final (name, screen) in [
    ('l’onglet des listes nomme chaque vignette', const ListsScreen()),
    (
      'une liste nomme chacune de ses actions',
      const ListDetailScreen(listId: 2)
    ),
  ]) {
    testWidgets(name, (tester) async {
      final handle = tester.ensureSemantics();
      phone(tester);
      final api = _Api();
      final auth = _Auth(api);
      addTearDown(auth.dispose);
      final lists = WatchListsProvider(api);
      addTearDown(lists.dispose);
      await lists.load();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<WatchListsProvider>.value(value: lists),
          // Une liste propose de demander ses titres manquants.
          ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
        ],
        child: MaterialApp(home: screen),
      ));
      await tester.pumpAndSettle();

      await expectEveryTargetNamed(tester);
      handle.dispose();
    });
  }

  for (final (name, size, mode) in [
    ('mobile', const Size(390, 844), CalendarViewMode.program),
    ('bureau Programme', const Size(1280, 800), CalendarViewMode.program),
    ('bureau Mois', const Size(1280, 800), CalendarViewMode.month),
  ]) {
    testWidgets('le calendrier nomme chaque action ($name)', (tester) async {
      final handle = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);

      final calendar = CalendarProvider(_Api(), clock: DateTime(2026, 11, 27));
      addTearDown(calendar.dispose);
      await calendar.load();
      calendar.setDesktopMode(mode);

      await tester.pumpWidget(ChangeNotifierProvider<CalendarProvider>.value(
        value: calendar,
        child: const MaterialApp(
          home: CalendarScreen(),
        ),
      ));
      await tester.pumpAndSettle();

      await expectEveryTargetNamed(tester);
      handle.dispose();
    });
  }
}
