import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/tonight_idea.dart';
import 'package:onyx/providers/tonight_provider.dart';
import 'package:onyx/screens/home/home_tonight_card.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/tv_mode.dart';
import 'package:provider/provider.dart';

/// « Une idée pour ce soir » sur l'accueil (ADR
/// 2026-12-25-fytroz-une-idee-pour-ce-soir).

TonightIdea _idea(int id, String title, {String because = ''}) => TonightIdea(
      media: Media.fromJson({
        'id': id,
        'type': 'movie',
        'title': title,
        'duration': 98 * 60,
        'release_date': '2021-03-04',
        'created_at': '2026-09-01T10:00:00Z',
      }),
      genreIds: const [53],
      because: because,
    );

/// Un serveur qui propose [ideas] dans l'ordre, puis plus rien.
class _Server extends ApiClient {
  _Server(this.ideas);

  final List<TonightIdea> ideas;
  final List<int> seen = [];
  bool down = false;

  TonightIdea? get _current => ideas.isEmpty ? null : ideas.first;

  void _answer() {
    if (down) throw StateError('muet');
  }

  @override
  Future<TonightIdea?> getTonight() async {
    _answer();
    return _current;
  }

  @override
  Future<TonightIdea?> nextTonight(int mediaId) async {
    _answer();
    ideas.removeWhere((idea) => idea.media.id == mediaId);
    return _current;
  }

  @override
  Future<Map<String, dynamic>> setMediaWatched(
      int mediaId, bool watched) async {
    _answer();
    seen.add(mediaId);
    ideas.removeWhere((idea) => idea.media.id == mediaId);
    return {};
  }
}

void main() {
  test('« Autre idée » va jusqu’à la dernière, puis le dit', () async {
    final tonight =
        TonightProvider(_Server([_idea(1, 'Phare'), _idea(2, 'Borée')]));
    await tonight.load();
    expect(tonight.idea?.media.id, 1);
    expect(await tonight.next(), isTrue);
    expect(tonight.idea?.media.id, 2);
    expect(await tonight.next(), isFalse);
    expect(tonight.idea, isNull);
  });

  test('« Déjà vu » marque le film et passe au suivant', () async {
    final server = _Server([_idea(1, 'Phare'), _idea(2, 'Borée')]);
    final tonight = TonightProvider(server);
    await tonight.load();
    expect(await tonight.markSeen(), isTrue);
    expect(server.seen, [1]);
    expect(tonight.idea?.media.id, 2);
  });

  test('un serveur muet laisse l’idée en place', () async {
    final server = _Server([_idea(1, 'Phare')]);
    final tonight = TonightProvider(server);
    await tonight.load();
    server.down = true;
    await tonight.load();
    await expectLater(tonight.next(), throwsStateError);
    expect(tonight.idea?.media.id, 1);
    expect(tonight.busy, isFalse);
  });

  for (final (name, width, tv) in [
    ('téléphone', 375.0, false),
    ('ordinateur', 1300.0, false),
    ('téléviseur', 1300.0, true),
  ]) {
    testWidgets('la carte sur $name', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final server = _Server([
        _idea(1, 'Le Dernier Phare', because: 'Les Marées noires'),
        _idea(2, 'Station Borée'),
      ]);
      final tonight = TonightProvider(server);
      await tonight.load();
      final played = <int>[];
      await tester.pumpWidget(
        ChangeNotifierProvider<TonightProvider>.value(
          value: tonight,
          child: MaterialApp(
            home: TvScope(
              isTv: tv,
              child: Scaffold(
                body: HomeTonightCard(
                  onPlay: (film) => played.add(film.id),
                  onOpen: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Le Dernier Phare'), findsOneWidget);
      expect(find.text('Parce que vous avez regardé Les Marées noires'),
          findsOneWidget);
      expect(find.textContaining('Thriller'), findsOneWidget);

      // « Déjà vu » n'est jamais seul sur sa ligne, même sur un téléphone.
      expect(tester.getCenter(find.text('Déjà vu')).dy,
          tester.getCenter(find.text('Autre idée')).dy);

      await tester.tap(find.text('Regarder'));
      expect(played, [1]);

      await tester.tap(find.text('Autre idée'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Station Borée'), findsOneWidget);
      expect(find.textContaining('Parce que'), findsNothing);
    });
  }

  testWidgets('rien sans idée', (tester) async {
    final tonight = TonightProvider(_Server([]));
    await tonight.load();
    await tester.pumpWidget(
      ChangeNotifierProvider<TonightProvider>.value(
        value: tonight,
        child: MaterialApp(
          home: Scaffold(
            body: HomeTonightCard(onPlay: (_) {}, onOpen: (_) {}),
          ),
        ),
      ),
    );
    expect(find.text('Une idée pour ce soir'), findsNothing);
  });
}
