import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/request_catalog_filters.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/home_provider.dart';
import 'package:onyx/providers/library_provider.dart';
import 'package:onyx/screens/library/library_filters.dart';
import 'package:onyx/screens/library/library_screen.dart';
import 'package:onyx/screens/library/widgets/animation_filter_button.dart';
import 'package:onyx/screens/library/widgets/library_spotlight_prefetch.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/media_details_cache.dart';
import 'package:onyx/tv/tv_mode.dart';
import 'package:onyx/utils/poster_grid_zoom.dart';
import 'package:onyx/utils/search_match.dart';
import 'package:onyx/widgets/global/media_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Le filtre Animation : un geste dans Films et Séries pour ne voir que
/// l'animation, ou pour la retirer, et une capsule rapide dans les Demandes.
/// Voir l'ADR 2026-12-15-tsuky-filtre-animation.

HomeMediaItem _movie(int id, String title, {bool animation = false}) =>
    HomeMediaItem(
      media: Media(
        id: id,
        type: MediaType.movie,
        title: title,
        duration: 6000,
        isAnimation: animation,
        createdAt: DateTime(2026, 1, 30 - id),
      ),
      currentPositionSeconds: 0,
      isFinished: false,
      duration: 6000,
    );

final _withAnimation = [
  _movie(1, 'Le Voyage de Chihiro', animation: true),
  _movie(2, 'Dune'),
  _movie(3, 'Coco', animation: true),
];

final _withoutAnimation = [_movie(4, 'Dune'), _movie(5, 'Heat')];

class _Api extends ApiClient {
  _Api(this.movies);

  final List<HomeMediaItem> movies;

  @override
  Future<List<HomeMediaItem>> getLibraryMovies(MediaLibrary library) async =>
      movies;

  @override
  Future<MediaDetails> getMediaDetails(int mediaId) async => MediaDetails(
        id: mediaId,
        type: MediaType.movie,
        title: 'Film $mediaId',
      );
}

const _library = MediaLibrary(id: 1, name: 'Films', kind: LibraryKind.movies);

Future<void> _pump(WidgetTester tester, List<HomeMediaItem> movies,
    {Size size = const Size(1600, 1000)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _Api(movies);
  await tester.pumpWidget(MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider(api)),
      ChangeNotifierProvider(create: (_) => HomeProvider(api)),
      ChangeNotifierProvider(create: (_) => LibraryProvider(api)),
    ],
    child: const MaterialApp(home: LibraryScreen(library: _library)),
  ));
  await tester.pumpAndSettle();
}

List<String> _shown(WidgetTester tester) => [
      for (final card in tester.widgetList<MediaCard>(find.byType(MediaCard)))
        card.media.title,
    ];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MediaDetailsCache.clear();
    LibrarySpotlightPrefetch.resetForTest();
    PosterGridZoom.instance.resetForTest();
    TvMode.enabled.value = false;
  });

  test('le serveur dit animation, la fiche le garde', () {
    final media = Media.fromJson({
      'id': 1,
      'type': 'movie',
      'title': 'Coco',
      'animation': true,
    });
    expect(media.isAnimation, isTrue);
    expect(Media.fromJson(media.toJson()).isAnimation, isTrue);
    expect(
        Media.fromJson({'id': 2, 'type': 'movie', 'title': 'Dune'}).isAnimation,
        isFalse);
  });

  group('LibraryFilters et le choix Animation', () {
    List<String> titles(List<HomeMediaItem> movies, LibraryFilters f) => [
          for (final e in f.apply([
            for (final m in movies) (media: m.media, movie: m),
          ], titleKey: titleSortKey))
            e.media.title,
        ];

    test('seulement l’animation, ou tout sauf elle', () {
      expect(
          titles(_withAnimation,
              const LibraryFilters(animation: LibraryAnimationFilter.only)),
          ['Le Voyage de Chihiro', 'Coco']);
      expect(
          titles(_withAnimation,
              const LibraryFilters(animation: LibraryAnimationFilter.without)),
          ['Dune']);
      expect(
          const LibraryFilters(animation: LibraryAnimationFilter.only)
              .activeCount,
          1);
    });

    test(
        'sans aucun titre d’animation, un choix resté posé ne vide pas la '
        'grille', () {
      expect(
          titles(_withoutAnimation,
              const LibraryFilters(animation: LibraryAnimationFilter.only)),
          ['Dune', 'Heat']);
    });
  });

  testWidgets(
      'le bouton Animation de l’en-tête ne garde que l’animation, puis la '
      'retire', (tester) async {
    await _pump(tester, _withAnimation);
    expect(find.byType(AnimationFilterButton), findsOneWidget);

    await tester.tap(find.byType(AnimationFilterButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Animation seulement').last);
    await tester.pumpAndSettle();
    expect(_shown(tester), ['Le Voyage de Chihiro', 'Coco']);

    await tester.tap(find.byType(AnimationFilterButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sans animation').last);
    await tester.pumpAndSettle();
    expect(_shown(tester), ['Dune']);
  });

  testWidgets('une bibliothèque sans animation ne propose pas le choix',
      (tester) async {
    await _pump(tester, _withoutAnimation);
    expect(find.byType(AnimationFilterButton), findsNothing);
  });

  testWidgets('sur téléphone, le choix tient en une icône', (tester) async {
    await _pump(tester, _withAnimation, size: const Size(390, 844));
    expect(find.byType(AnimationFilterButton), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AnimationFilterButton),
            matching: find.text('Animation')),
        findsNothing);
  });

  test('la capsule Animation des Demandes coche le genre 16, et le décoche',
      () {
    const base = RequestCatalogFilters(genres: [35]);
    final on = base.toggleAnimation();
    expect(on.genres, [35, RequestCatalogFilters.animationGenre]);
    expect(on.hasAnimation, isTrue);
    expect(on.toggleAnimation().genres, [35]);
  });
}
