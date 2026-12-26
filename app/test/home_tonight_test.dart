import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/tonight_idea.dart';
import 'package:onyx/providers/tonight_provider.dart';
import 'package:onyx/screens/home/home_tonight_card.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/tv_mode.dart';
import 'package:provider/provider.dart';

/// « Des idées pour ce soir » sur l'accueil (ADR
/// 2026-12-25-fytroz-une-idee-pour-ce-soir).

TonightIdea _idea(int id, String title,
        {String because = '', String type = 'movie'}) =>
    TonightIdea(
      media: Media.fromJson({
        'id': id,
        'type': type,
        'title': title,
        'duration': 98 * 60,
        'release_date': '2021-03-04',
        'created_at': '2026-09-01T10:00:00Z',
      }),
      genreIds: const [53],
      because: because,
    );

/// Un serveur qui montre les trois premières de [waiting] ; une idée écartée est
/// remplacée à sa place.
class _Server extends ApiClient {
  _Server(List<TonightIdea> all)
      : shown = all.take(3).toList(),
        waiting = all.skip(3).toList();

  final List<TonightIdea> shown;
  final List<TonightIdea> waiting;
  final List<int> seen = [];
  final List<int> seenShows = [];
  bool down = false;

  void _answer() {
    if (down) throw StateError('muet');
  }

  void _pass(int id) {
    final place = shown.indexWhere((idea) => idea.media.id == id);
    shown.removeAt(place);
    if (waiting.isNotEmpty) shown.insert(place, waiting.removeAt(0));
  }

  @override
  Future<List<TonightIdea>> getTonight() async {
    _answer();
    return [...shown];
  }

  @override
  Future<List<TonightIdea>> nextTonight(int mediaId,
      {bool seen = false}) async {
    _answer();
    if (seen) seenShows.add(mediaId);
    _pass(mediaId);
    return [...shown];
  }

  @override
  Future<Map<String, dynamic>> setMediaWatched(
      int mediaId, bool watched) async {
    _answer();
    seen.add(mediaId);
    _pass(mediaId);
    return {};
  }
}

List<int> _ids(TonightProvider tonight) =>
    [for (final idea in tonight.ideas) idea.media.id];

List<TonightIdea> _evening() => [
      _idea(1, 'Le Dernier Phare', because: 'Les Marées noires'),
      _idea(2, 'Borée', type: 'show', because: 'Le Phare'),
      _idea(3, 'Contre-courant'),
      _idea(4, 'Station Sud'),
    ];

void main() {
  test(
      '« Autre idée » change une carte à sa place, puis dit qu’il n’y en a '
      'plus', () async {
    final tonight = TonightProvider(_Server(_evening()));
    await tonight.load();
    expect(_ids(tonight), [1, 2, 3]);
    expect(await tonight.next(tonight.ideas[1]), isTrue);
    expect(_ids(tonight), [1, 4, 3]);
    expect(await tonight.next(tonight.ideas[1]), isFalse);
    expect(_ids(tonight), [1, 3]);
  });

  test('« Déjà vu » : le film par sa route, la série avec ses épisodes',
      () async {
    final server = _Server(_evening());
    final tonight = TonightProvider(server);
    await tonight.load();
    await tonight.markSeen(tonight.ideas[0]);
    expect(server.seen, [1]);
    expect(_ids(tonight), [4, 2, 3]);
    await tonight.markSeen(tonight.ideas[1]);
    expect(server.seenShows, [2]);
    expect(server.seen, [1]);
  });

  test('un serveur muet laisse les idées en place', () async {
    final server = _Server(_evening());
    final tonight = TonightProvider(server);
    await tonight.load();
    server.down = true;
    await tonight.load();
    await expectLater(tonight.next(tonight.ideas.first), throwsStateError);
    expect(_ids(tonight), [1, 2, 3]);
    expect(tonight.busy, isFalse);
  });

  Future<List<Media>> pump(
      WidgetTester tester, TonightProvider tonight, double width,
      {bool tv = false}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tonight.load();
    final played = <Media>[];
    await tester.pumpWidget(
      ChangeNotifierProvider<TonightProvider>.value(
        value: tonight,
        child: MaterialApp(
          home: TvScope(
            isTv: tv,
            child: Scaffold(
              body: HomeTonightCard(onPlay: played.add, onOpen: (_) {}),
            ),
          ),
        ),
      ),
    );
    return played;
  }

  for (final (name, width, tv, cards) in [
    ('un téléphone', 375.0, false, 3),
    ('une tablette', 760.0, false, 2),
    ('un ordinateur', 1300.0, false, 3),
    ('un grand écran', 1900.0, false, 3),
    ('un téléviseur', 1300.0, true, 3),
  ]) {
    testWidgets('les cartes sur $name', (tester) async {
      final played = await pump(
          tester, TonightProvider(_Server(_evening())), width,
          tv: tv);
      expect(tester.takeException(), isNull);
      expect(find.text('Des idées pour ce soir'), findsOneWidget);
      expect(find.text('Regarder'), findsNWidgets(cards));
      expect(find.text('Parce que vous avez regardé Les Marées noires'),
          findsOneWidget);
      expect(find.text('Série'), findsOneWidget);
      expect(find.textContaining('Thriller'), findsNWidgets(cards));

      // « Déjà vu » n'est jamais seul sur sa ligne, même sur un téléphone.
      expect(tester.getCenter(find.text('Déjà vu').first).dy,
          tester.getCenter(find.text('Autre idée').first).dy);

      await tester.tap(find.text('Regarder').first);
      expect(played.single.id, 1);

      await tester.tap(find.text('Autre idée').first);
      await tester.pumpAndSettle();
      expect(find.text('Station Sud'), findsOneWidget);
      expect(find.text('Le Dernier Phare'), findsNothing);
      expect(find.text('Borée'), findsOneWidget);
    });
  }

  testWidgets('la carte dit qu’elle cherche, et un second appui ne compte pas',
      (tester) async {
    final server = _Server([..._evening(), _idea(5, 'Cap Nord')]);
    await pump(tester, TonightProvider(server), 1300);
    await tester.tap(find.text('Autre idée').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Recherche d’un autre film…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Le même bouton, puis celui de la carte d'à côté.
    await tester.tap(find.text('Autre idée').first);
    await tester.tap(find.text('Déjà vu').at(1));
    await tester.pumpAndSettle();
    expect(find.text('Station Sud'), findsOneWidget);
    expect(find.text('Borée'), findsOneWidget);
    expect(server.seenShows, isEmpty);
    expect(server.waiting.single.media.id, 5);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('« Déjà vu » dit que c’est noté', (tester) async {
    await pump(tester, TonightProvider(_Server(_evening())), 375);
    await tester.tap(find.text('Déjà vu').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('C’est noté'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.text('Station Sud'), findsOneWidget);
  });

  testWidgets('un serveur muet rend la carte comme elle était', (tester) async {
    final server = _Server(_evening());
    await pump(tester, TonightProvider(server), 1300);
    server.down = true;
    await tester.tap(find.text('Autre idée').first);
    await tester.pumpAndSettle();
    expect(find.text('Le Dernier Phare'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('la télécommande garde sa place quand le titre change',
      (tester) async {
    await pump(tester, TonightProvider(_Server(_evening())), 1300, tv: true);
    final button = find.ancestor(
        of: find.text('Autre idée').first,
        matching: find.bySubtype<OutlinedButton>());
    Focus.of(tester.element(find.text('Autre idée').first)).requestFocus();
    await tester.pump();
    final focused = FocusManager.instance.primaryFocus;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Station Sud'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, focused);
  });

  testWidgets('une idée seule ne s’étire pas sur tout l’écran', (tester) async {
    await pump(tester, TonightProvider(_Server([_idea(1, 'Phare')])), 1900);
    expect(find.text('Une idée pour ce soir'), findsOneWidget);
    expect(tester.getSize(find.byType(InkWell).first).width,
        lessThanOrEqualTo(640));
  });

  testWidgets('rien sans idée', (tester) async {
    await pump(tester, TonightProvider(_Server([])), 1300);
    expect(find.textContaining('pour ce soir'), findsNothing);
  });
}
