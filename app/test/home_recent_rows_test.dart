import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/home/home_recent_rows.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les rangées de l'accueil portent le nom des bibliothèques du serveur
/// (ADR-0058) : l'app n'en écrit plus le titre.

Map<String, dynamic> _media(int id, String type, String title) => {
      'id': id,
      'type': type,
      'title': title,
      'created_at': '2026-09-01T10:00:00Z',
    };

Future<List<int>> _pump(WidgetTester tester, HomeResponse data) async {
  tester.view.physicalSize = const Size(1300, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final opened = <int>[];
  await tester.pumpWidget(Provider<ApiClient>.value(
    value: ApiClient(),
    child: MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: homeRecentSlivers(
            data: data,
            isTv: false,
            onOpenLibrary: opened.add,
            onSeeAllMovies: () => opened.add(-1),
            onSeeAllShows: () => opened.add(-2),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
  return opened;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('une rangée par bibliothèque, sous son nom', (tester) async {
    final data = HomeResponse.fromJson({
      'recent_movies': [_media(1, 'movie', 'Noël 2019')],
      'recent_shows': [_media(2, 'show', 'Naruto')],
      'libraries': [
        {
          'id': 4,
          'name': 'Vidéos de famille',
          'kind': 'other',
          'items': [_media(1, 'movie', 'Noël 2019')],
        },
        {
          'id': 7,
          'name': 'Animés',
          'kind': 'shows',
          'items': [_media(2, 'show', 'Naruto')],
        },
      ],
    });
    expect(data.libraries.first.kind, LibraryKind.other);

    await _pump(tester, data);

    expect(find.text('Derniers ajouts · Vidéos de famille'), findsOneWidget);
    expect(find.text('Derniers ajouts · Animés'), findsOneWidget);
    expect(find.text('Films récents'), findsNothing);
    expect(find.text('Séries récentes'), findsNothing);
    expect(find.text('Noël 2019'), findsOneWidget);
    expect(find.text('Naruto'), findsOneWidget);
  });

  // ADR 2026-12-18-fytroz-la-page-de-l-enfant : l'enfant retrouve ce que ses
  // parents viennent de lui ouvrir, sans le chercher.
  testWidgets('« Ajouté pour toi » passe devant, au nom du parent s’il est seul',
      (tester) async {
    Map<String, dynamic> added(int id, String title, String by) => {
          'media': _media(id, 'movie', title),
          'hidden': false,
          'by': by,
          'at': '2026-12-18T10:00:00Z',
        };
    HomeResponse home(List<Map<String, dynamic>> titles) =>
        HomeResponse.fromJson({
          'recent_movies': [_media(1, 'movie', 'Dune')],
          'added_for_you': titles,
        });

    await _pump(tester, home([added(2, 'Totoro', 'maman')]));
    expect(find.text('Ajouté pour toi par maman'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Ajouté pour toi par maman')).dy,
      lessThan(tester.getTopLeft(find.text('Films récents')).dy),
    );

    await _pump(tester,
        home([added(2, 'Totoro', 'maman'), added(3, 'Ponyo', 'papa')]));
    expect(find.text('Ajouté pour toi'), findsOneWidget);

    await _pump(tester, home(const []));
    expect(find.textContaining('Ajouté pour toi'), findsNothing);
  });

  // La progression d'une lecture refait « Reprendre » : elle effaçait au
  // passage les rangées arrivées après elle dans la réponse.
  test('refaire « Reprendre » garde toutes les autres rangées', () {
    final home = HomeResponse.fromJson({
      'recent_movies': [_media(1, 'movie', 'Dune')],
      'libraries': [
        {'id': 4, 'name': 'Films', 'kind': 'movies', 'items': <Object>[]},
      ],
      'added_for_you': [
        {
          'media': _media(2, 'movie', 'Totoro'),
          'by': 'maman',
          'at': '2026-12-18T10:00:00Z',
        },
      ],
    }).withContinueWatching(const []);

    expect(home.recentMovies, hasLength(1));
    expect(home.libraries, hasLength(1));
    expect(home.addedForYou, hasLength(1));
  });

  // Un serveur d'avant les bibliothèques (ADR-0013) n'envoie pas ces rangées.
  testWidgets('un serveur plus ancien garde ses deux rangées', (tester) async {
    final data = HomeResponse.fromJson({
      'recent_movies': [_media(1, 'movie', 'Dune')],
      'recent_shows': <Object>[],
    });

    await _pump(tester, data);

    expect(find.text('Films récents'), findsOneWidget);
    // Une rangée vide ne s'affiche pas.
    expect(find.text('Séries récentes'), findsNothing);
    expect(find.textContaining('Derniers ajouts'), findsNothing);
  });
}
