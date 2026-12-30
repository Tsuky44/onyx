import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/tonight_answer.dart';
import 'package:onyx/models/tonight_idea.dart';
import 'package:onyx/providers/tonight_provider.dart';
import 'package:onyx/screens/home/home_tonight_card.dart';
import 'package:onyx/screens/home/tonight/tonight_accordion.dart';
import 'package:onyx/screens/home/tonight/tonight_panel.dart';
import 'package:onyx/screens/home/tonight/tonight_text.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/media_details_cache.dart';
import 'package:onyx/tv/tv_mode.dart';
import 'package:provider/provider.dart';

import 'support/tv_nav_harness.dart';

/// « Des idées pour ce soir » sur l'accueil (ADR
/// 2026-12-25-fytroz-une-idee-pour-ce-soir et
/// 2026-12-28-fytroz-les-idees-du-soir-en-panorama).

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
  TonightOff? off;

  TonightAnswer _tonight() => TonightAnswer(
      ideas: off == null ? [...shown] : const [], off: off, canTurnOff: true);

  void _answer() {
    if (down) throw StateError('muet');
  }

  void _pass(int id) {
    final place = shown.indexWhere((idea) => idea.media.id == id);
    shown.removeAt(place);
    if (waiting.isNotEmpty) shown.insert(place, waiting.removeAt(0));
  }

  @override
  Future<TonightAnswer> getTonight() async {
    _answer();
    return _tonight();
  }

  @override
  Future<TonightAnswer> setMyTonight(bool enabled) async {
    _answer();
    off = enabled ? null : TonightOff.self;
    return _tonight();
  }

  @override
  Future<TonightAnswer> nextTonight(int mediaId, {bool seen = false}) async {
    _answer();
    if (seen) seenShows.add(mediaId);
    _pass(mediaId);
    return _tonight();
  }

  /// Sans image large ni affiche : rien à télécharger dans un test.
  @override
  Future<MediaDetails> getMediaDetails(int mediaId) async =>
      MediaDetails(id: mediaId, type: MediaType.movie, title: '');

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

/// Le titre du panneau ouvert, ou de la seule carte.
String _openTitle(WidgetTester tester) => tester
    .widgetList<TonightPanel>(find.byType(TonightPanel))
    .firstWhere((panel) => panel.open)
    .idea
    .media
    .title;

/// Un bouton qu'on peut toucher : ceux d'un panneau replié ou d'une carte hors
/// de l'écran n'en sont pas.
Finder _button(String label) => find.text(label).hitTestable();

/// [text] dans le contenu d'un panneau, sans le titre d'un panneau replié.
Finder _written(String text) =>
    find.descendant(of: find.byType(TonightText), matching: find.text(text));

void main() {
  setUp(MediaDetailsCache.clear);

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

  test('couper les idées les retire, les remettre les rend', () async {
    final tonight = TonightProvider(_Server(_evening()));
    await tonight.load();
    await tonight.setEnabled(false);
    expect(tonight.ideas, isEmpty);
    expect(tonight.off, TonightOff.self);
    await tonight.setEnabled(true);
    expect(_ids(tonight), [1, 2, 3]);
    expect(tonight.off, isNull);
  });

  // La réponse d'une recherche d'avant le choix ne doit pas ramener les cartes.
  test('couper pendant une recherche la laisse sans effet', () async {
    final tonight = TonightProvider(_Server(_evening()));
    await tonight.load();
    final searching = tonight.next(tonight.ideas.first);
    await tonight.setEnabled(false);
    await searching;
    expect(tonight.ideas, isEmpty);
    expect(tonight.busy, isFalse);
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
      {double height = 900, bool tv = false}) async {
    tester.view.physicalSize = Size(width, height);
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

  for (final (name, width, tv) in [
    ('un téléphone', 375.0, false),
    ('une petite tablette', 620.0, false),
    ('une tablette', 760.0, false),
    ('un ordinateur', 1300.0, false),
    ('un grand écran', 1900.0, false),
    ('un téléviseur', 1300.0, true),
  ]) {
    testWidgets('une idée ouverte sur $name', (tester) async {
      final played = await pump(
          tester, TonightProvider(_Server(_evening())), width,
          tv: tv);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Des idées pour ce soir'), findsOneWidget);
      expect(_openTitle(tester), 'Le Dernier Phare');
      expect(_button('Regarder'), findsOneWidget);
      expect(_written('Parce que vous avez regardé Les Marées noires'),
          findsOneWidget);
      expect(_written('Série'), findsOneWidget);

      // « Déjà vu » n'est jamais seul sur sa ligne, même sur un téléphone.
      expect(tester.getCenter(_button('Déjà vu')).dy,
          tester.getCenter(_button('Autre idée')).dy);

      await tester.tap(_button('Regarder'));
      expect(played.single.id, 1);

      await tester.tap(_button('Autre idée'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_openTitle(tester), 'Station Sud');
      expect(_written('Le Dernier Phare'), findsNothing);
      expect(_written('Borée'), findsOneWidget);
    });
  }

  testWidgets('un texte agrandi tient dans la carte', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final width in [375.0, 760.0, 1300.0]) {
      await pump(tester, TonightProvider(_Server(_evening())), width);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'largeur $width');
    }
  });

  testWidgets('la souris ouvre l’idée qu’elle survole et replie l’autre',
      (tester) async {
    await pump(tester, TonightProvider(_Server(_evening())), 1300);
    await tester.pumpAndSettle();
    Rect panel(int place) =>
        tester.getRect(find.byType(TonightPanel).at(place));
    final wide = panel(0).width;
    final folded = panel(1).width;
    expect(wide, greaterThan(3 * folded));
    // Les trois tiennent dans les marges de la page.
    expect(panel(0).left, 48);
    expect(panel(2).right, moreOrLessEquals(1300 - 48, epsilon: 0.01));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(panel(1).center);
    await tester.pumpAndSettle();
    expect(_openTitle(tester), 'Borée');
    expect(panel(1).width, moreOrLessEquals(wide, epsilon: 0.01));
    expect(panel(0).width, moreOrLessEquals(folded, epsilon: 0.01));
    expect(panel(2).right, moreOrLessEquals(1300 - 48, epsilon: 0.01));
  });

  // Sur une fenêtre de 3 800 px, le panneau ouvert faisait 7,6:1 : son image
  // n'était plus qu'une tranche.
  for (final (width, height) in [
    (2560.0, 1440.0),
    (3440.0, 1440.0),
    (3840.0, 2160.0),
  ]) {
    testWidgets(
        'sur ${width.round()} × ${height.round()}, la place en plus va aux '
        'bandes', (tester) async {
      await pump(tester, TonightProvider(_Server(_evening())), width,
          height: height);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      Rect panel(int place) =>
          tester.getRect(find.byType(TonightPanel).at(place));
      expect(panel(0).width / panel(0).height, lessThan(2.9));
      expect(panel(0).height, inInclusiveRange(500, 640));
      expect(panel(1).width, greaterThan(320));
      expect(panel(1).width, lessThan(0.61 * panel(0).width));
      expect(panel(2).right, moreOrLessEquals(width - 48, epsilon: 0.01));
    });
  }

  testWidgets('toucher une idée repliée l’ouvre, sans rien lancer',
      (tester) async {
    final played =
        await pump(tester, TonightProvider(_Server(_evening())), 1300);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(TonightPanel).at(2)));
    await tester.pumpAndSettle();
    expect(_openTitle(tester), 'Contre-courant');
    expect(played, isEmpty);
    await tester.tap(_button('Regarder'));
    expect(played.single.id, 3);
  });

  testWidgets('sur un téléphone, glisser passe à l’idée suivante',
      (tester) async {
    final played =
        await pump(tester, TonightProvider(_Server(_evening())), 375);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-280, 0));
    await tester.pumpAndSettle();
    await tester.tap(_button('Regarder'));
    expect(played.single.id, 2);
  });

  testWidgets('la carte dit qu’elle cherche, et un second appui ne compte pas',
      (tester) async {
    final server = _Server([..._evening(), _idea(5, 'Cap Nord')]);
    await pump(tester, TonightProvider(server), 1300);
    await tester.pumpAndSettle();
    await tester.tap(_button('Autre idée'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Recherche d’un autre film…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Le même bouton, puis son voisin.
    await tester.tap(_button('Autre idée'));
    await tester.tap(_button('Déjà vu'));
    await tester.pumpAndSettle();
    expect(_openTitle(tester), 'Station Sud');
    expect(server.seen, isEmpty);
    expect(server.waiting.single.media.id, 5);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('« Déjà vu » dit que c’est noté', (tester) async {
    await pump(tester, TonightProvider(_Server(_evening())), 375);
    await tester.pumpAndSettle();
    await tester.tap(_button('Déjà vu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('C’est noté'), findsOneWidget);
    expect(find.byType(TonightSeenMark), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.byType(TonightSeenMark), findsNothing);
    expect(_openTitle(tester), 'Station Sud');
  });

  testWidgets('un serveur muet rend la carte comme elle était', (tester) async {
    final server = _Server(_evening());
    await pump(tester, TonightProvider(server), 1300);
    await tester.pumpAndSettle();
    server.down = true;
    await tester.tap(_button('Autre idée'));
    await tester.pumpAndSettle();
    expect(_openTitle(tester), 'Le Dernier Phare');
    expect(_written('Le Dernier Phare'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  TvNavHarness.forEachEngine((engine) {
    /// Le titre du panneau où est la télécommande, et le bouton.
    (String?, String?) remote(TvNavHarness tv) => (
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<TonightPanel>()
              ?.idea
              .media
              .title,
          tv.focusedLabel,
        );

    testWidgets('la télécommande ouvre l’idée voisine et arrive sur Regarder',
        (tester) async {
      final tonight = TonightProvider(_Server(_evening()));
      await tonight.load();
      final tv = await TvNavHarness.pump(
        tester,
        engine: engine,
        Scaffold(body: HomeTonightCard(onPlay: (_) {}, onOpen: (_) {})),
        around: (app) => ChangeNotifierProvider<TonightProvider>.value(
            value: tonight, child: app),
      );
      Focus.of(tester.element(_button('Regarder'))).requestFocus();
      await TvNavHarness.settle(tester);
      expect(remote(tv), ('Le Dernier Phare', 'Regarder'));

      await tv.press(TraversalDirection.right);
      await tv.press(TraversalDirection.right);
      expect(remote(tv), ('Le Dernier Phare', 'Déjà vu'));
      await tv.press(TraversalDirection.right);
      expect(_openTitle(tester), 'Borée');
      expect(remote(tv), ('Borée', 'Regarder'));

      await tv.press(TraversalDirection.left);
      expect(remote(tv), ('Le Dernier Phare', 'Regarder'));
    });

    // Un panneau replié est plus haut que « Regarder », donc plus proche de qui
    // descend d'une carte de droite : y entrer changeait d'idée.
    testWidgets('la télécommande entre par l’idée ouverte, puis la retrouve',
        (tester) async {
      Widget row(String name) => Row(children: [
            for (var i = 0; i < 6; i++)
              Expanded(
                child: TextButton(
                  autofocus: name == 'Haut' && i == 5,
                  onPressed: () {},
                  child: Text('$name $i'),
                ),
              ),
          ]);
      final tonight = TonightProvider(_Server(_evening()));
      await tonight.load();
      final tv = await TvNavHarness.pump(
        tester,
        engine: engine,
        Scaffold(
          body: Column(children: [
            row('Haut'),
            HomeTonightCard(onPlay: (_) {}, onOpen: (_) {}),
            row('Bas'),
          ]),
        ),
        around: (app) => ChangeNotifierProvider<TonightProvider>.value(
            value: tonight, child: app),
      );
      expect(tv.focusedLabel, 'Haut 5');

      await tv.press(TraversalDirection.down);
      expect(remote(tv), ('Le Dernier Phare', 'Regarder'));
      for (var i = 0; i < 3; i++) {
        await tv.press(TraversalDirection.right);
      }
      expect(remote(tv), ('Borée', 'Regarder'));

      await tv.press(TraversalDirection.down);
      expect(tv.focusedLabel, startsWith('Bas'));
      await tv.press(TraversalDirection.up);
      expect(remote(tv).$1, 'Borée');
      expect(_openTitle(tester), 'Borée');

      await tv.press(TraversalDirection.up);
      expect(tv.focusedLabel, startsWith('Haut'));
      await tv.press(TraversalDirection.down);
      expect(remote(tv).$1, 'Borée');
      expect(_openTitle(tester), 'Borée');
    });

    testWidgets('la télécommande garde sa place quand le titre change',
        (tester) async {
      final tonight = TonightProvider(_Server(_evening()));
      await tonight.load();
      final tv = await TvNavHarness.pump(
        tester,
        engine: engine,
        Scaffold(body: HomeTonightCard(onPlay: (_) {}, onOpen: (_) {})),
        around: (app) => ChangeNotifierProvider<TonightProvider>.value(
            value: tonight, child: app),
      );
      Focus.of(tester.element(_button('Autre idée'))).requestFocus();
      await TvNavHarness.settle(tester);
      final focused = FocusManager.instance.primaryFocus;
      await tv.select();
      await tester.pumpAndSettle();
      expect(_openTitle(tester), 'Station Sud');
      expect(FocusManager.instance.primaryFocus, focused);
    });
  });

  testWidgets('une idée seule ne s’étire pas sur tout l’écran', (tester) async {
    await pump(tester, TonightProvider(_Server([_idea(1, 'Phare')])), 1900);
    expect(find.text('Une idée pour ce soir'), findsOneWidget);
    expect(tester.getSize(find.byType(TonightPanel)).width,
        TonightAccordion.soloWidth);
  });

  testWidgets('rien sans idée', (tester) async {
    await pump(tester, TonightProvider(_Server([])), 1300);
    expect(find.textContaining('pour ce soir'), findsNothing);
  });
}
