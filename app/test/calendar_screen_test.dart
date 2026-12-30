import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/providers/calendar_provider.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/screens/calendar/calendar_screen.dart';
import 'package:onyx/screens/home/home_calendar_row.dart';
import 'package:onyx/theme/app_theme.dart';
import 'package:onyx/tv/tv_mode.dart';
import 'package:onyx/widgets/global/follow_show_button.dart';
import 'package:onyx/widgets/global/media_countdown.dart';
import 'package:onyx/widgets/global/poster_card.dart';
import 'package:provider/provider.dart';

import 'support/notice_bench.dart';

/// Un serveur qui rend le calendrier de la maquette, sans réseau. Les dates
/// partent du 27 novembre 2026.
class _CalendarServer extends ApiClient {
  final follows = <int>[];
  final unfollows = <int>[];

  static Map<String, dynamic> _ep(String date, int tmdb, String title,
          String source, int season, int episode,
          {String type = '',
          String episodeName = '',
          String backdropUrl = '',
          bool ready = false,
          int mediaId = 0}) =>
      {
        'id': 'tv:$tmdb:s${season}e$episode',
        'kind': 'show',
        'source': source,
        'tmdb_id': tmdb,
        'media_id': mediaId,
        'episode_media_id': ready ? 9000 + episode : 0,
        'title': title,
        'air_date': date,
        'season_number': season,
        'episode_number': episode,
        'episode_name': episodeName,
        'episode_type': type,
        'release_type': '',
        'poster_url': '',
        'backdrop_url': backdropUrl,
        'still_url': '',
        'ready': ready,
      };

  static Map<String, dynamic> _movie(
          String date, int tmdb, String title, String source,
          {String backdropUrl = ''}) =>
      {
        'id': 'movie:$tmdb',
        'kind': 'movie',
        'source': source,
        'tmdb_id': tmdb,
        'media_id': 0,
        'episode_media_id': 0,
        'title': title,
        'air_date': date,
        'season_number': 0,
        'episode_number': 0,
        'episode_name': '',
        'episode_type': '',
        'release_type': 'digital',
        'poster_url': '',
        'backdrop_url': backdropUrl,
        'still_url': '',
        'ready': false,
      };

  static Map<String, dynamic> _show(int tmdb, String title, String source) => {
        'tmdb_id': tmdb,
        'media_id': 0,
        'title': title,
        'source': source,
        'poster_url': '',
        'next_air_date': '',
        'next_season': 0,
        'next_episode': 0,
        'next_entry_id': '',
      };

  @override
  Future<CalendarFeed?> getCalendar({
    required DateTime from,
    required DateTime to,
    required DateTime today,
  }) async {
    return CalendarFeed.fromJson({
      'from': '2026-10-01',
      'to': '2027-05-26',
      'today': '2026-11-27',
      'entries': [
        _ep('2026-11-27', 1, 'Les Veilleurs', 'watching', 2, 9,
            episodeName: 'Le signal', ready: true),
        _ep('2026-11-27', 2, 'Orbite basse', 'followed', 1, 4,
            episodeName: 'Apogée'),
        _ep('2026-11-28', 3, 'Cendres', 'request', 3, 1,
            type: 'premiere', episodeName: 'Ce qui reste'),
        _movie('2026-11-30', 10, 'Le Dernier Phare', 'request'),
        _ep('2026-12-01', 4, 'Nord Sombre', 'watching', 1, 7,
            episodeName: 'La passe'),
        _ep('2026-12-02', 5, 'Halcyon', 'followed', 4, 10,
            type: 'finale', episodeName: 'Marée haute'),
        _ep('2026-12-03', 1, 'Les Veilleurs', 'watching', 2, 10,
            episodeName: 'Contre-jour'),
        _ep('2026-12-04', 6, 'La Ligue', 'followed', 5, 2,
            episodeName: 'Le pacte'),
        _ep('2026-12-05', 3, 'Cendres', 'request', 3, 2,
            episodeName: 'Braises'),
        _ep('2026-12-11', 6, 'La Ligue', 'followed', 5, 3,
            episodeName: 'Trois contre un'),
      ],
      'followed': [
        _show(1, 'Les Veilleurs', 'watching'),
        _show(2, 'Orbite basse', 'followed'),
        _show(3, 'Cendres', 'request'),
        _show(6, 'La Ligue', 'followed'),
        // Comme le vrai serveur : une série suivie revient dans la réponse.
        for (final id in follows) _show(id, 'Série $id', 'followed'),
      ],
    });
  }

  @override
  Future<void> followCalendarShow(int tmdbId) async => follows.add(tmdbId);

  @override
  Future<void> unfollowCalendarShow(int tmdbId) async => unfollows.add(tmdbId);
}

Future<CalendarProvider> _loadedProvider({_CalendarServer? server}) async {
  final provider = CalendarProvider(server ?? _CalendarServer(),
      clock: DateTime(2026, 11, 27));
  await provider.load();
  return provider;
}

Widget _wrap(
  WidgetTester tester, {
  required CalendarProvider provider,
  required Widget child,
  Size size = const Size(390, 844),
  bool isTv = false,
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  return ChangeNotifierProvider<CalendarProvider>.value(
    value: provider,
    child: TvScope(
      isTv: isTv,
      child: MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  setUp(NoticeBench.reset);

  testWidgets('mobile (< 700 px) affiche l’Agenda, filtre et gère les suivis',
      (tester) async {
    final provider = await _loadedProvider();
    addTearDown(provider.dispose);

    await tester.pumpWidget(_wrap(
      tester,
      provider: provider,
      size: const Size(390, 844),
      child: const CalendarScreen(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('À venir'), findsOneWidget);
    expect(find.text('Les Veilleurs'), findsOneWidget);
    expect(find.text('Le Dernier Phare'), findsOneWidget);

    // Le filtre « Séries » masque les films.
    await tester.tap(find.text('Séries'));
    await tester.pumpAndSettle();
    expect(find.text('Le Dernier Phare'), findsNothing);
    expect(find.text('Les Veilleurs'), findsOneWidget);

    // Ouverture du panneau « Gérer les séries suivies » et retrait d'une série.
    await tester.tap(find.byTooltip('Gérer les séries suivies'));
    await tester.pumpAndSettle();
    expect(find.text('Séries suivies'), findsOneWidget);

    await tester.tap(find.text('Ne plus suivre').first);
    await tester.pumpAndSettle();
    expect(NoticeBench.message, 'Retirée du calendrier');
  });

  testWidgets(
      'bureau (>= 700 px) affiche Programme (Option A), filtre et bascule vers Mois',
      (tester) async {
    final provider = await _loadedProvider();
    addTearDown(provider.dispose);

    await tester.pumpWidget(_wrap(
      tester,
      provider: provider,
      size: const Size(1280, 800),
      child: const CalendarScreen(embedded: true),
    ));
    await tester.pumpAndSettle();

    expect(find.text('À venir'), findsOneWidget);
    expect(find.text('Programme'), findsOneWidget);
    expect(find.text('Mois'), findsOneWidget);
    expect(find.text('Tout'), findsOneWidget);
    expect(find.text('Séries'), findsOneWidget);
    expect(find.text('Films'), findsOneWidget);
    expect(find.text('Demandés'), findsOneWidget);

    // Le bandeau met en avant la prochaine sortie avec le nom de l'épisode.
    expect(find.text('Voir la fiche'), findsOneWidget);
    expect(find.text('Jour J'), findsOneWidget);
    expect(find.text('S2 · É9 · Le signal'), findsOneWidget);
    expect(find.text('AUJ.'), findsOneWidget);

    // Sélection d'un jour dans la frise 14 jours : la frise reste épinglée.
    await tester.tap(find.text('28').first);
    await tester.pumpAndSettle();
    expect(find.text('AUJ.'), findsOneWidget);

    // Remonte tout en haut pour retrouver l'en-tête et tester les filtres.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();

    // Les filtres rapides s'appliquent tout de suite.
    await tester.tap(find.text('Films'));
    await tester.pumpAndSettle();
    expect(find.text('Le Dernier Phare'), findsWidgets);
    expect(find.text('Les Veilleurs'), findsNothing);

    await tester.tap(find.text('Demandés'));
    await tester.pumpAndSettle();
    expect(find.text('Cendres'), findsWidgets);
    expect(find.text('La Ligue'), findsNothing);
    // Le Dernier Phare (30 nov.) est plus bas dans la liste : on défile pour le voir.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Le Dernier Phare'), findsWidgets);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tout'));
    await tester.pumpAndSettle();

    // Bascule vers Mois : la grille et le panneau du jour sélectionné.
    await tester.tap(find.text('Mois'));
    await tester.pumpAndSettle();
    expect(find.text('Novembre 2026'), findsOneWidget);
    expect(find.text('LUN'), findsOneWidget);
    expect(find.text('ENSUITE'), findsOneWidget);

    // Le mois suivant ne contient pas aujourd'hui : la sélection passe au 1er.
    await tester.tap(find.byTooltip('Mois suivant'));
    await tester.pumpAndSettle();
    expect(find.text('Décembre 2026'), findsOneWidget);
    expect(find.text('Mardi 1 déc.'), findsOneWidget);
    expect(find.text('S1 · É7 · La passe'), findsOneWidget);

    await tester.tap(find.text('Aujourd’hui').first);
    await tester.pumpAndSettle();
    expect(find.text('Novembre 2026'), findsOneWidget);
    expect(find.text('Vendredi 27 nov.'), findsOneWidget);

    // Deux œuvres le 27 : la case montre la première et « +1 » ; le panneau
    // met Les Veilleurs en avant (déjà là : Lecture) et Orbite basse en ligne.
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('S2 · É9 · Le signal'), findsOneWidget);
    expect(find.text('Lecture'), findsOneWidget);
    expect(find.text('S1 · É4 · Apogée'), findsOneWidget);

    // La flèche du panneau saute au jour suivant qui a une sortie.
    await tester.tap(find.byTooltip('Jour suivant avec une sortie'));
    await tester.pumpAndSettle();
    expect(find.text('Samedi 28 nov.'), findsOneWidget);
    expect(find.text('S3 · É1 · Ce qui reste'), findsOneWidget);

    // Un jour vide propose la prochaine sortie, qui sélectionne son jour.
    // Le 29 octobre ouvre aussi la grille de novembre : le dernier est le bon.
    await tester.tap(find.text('29').last);
    await tester.pumpAndSettle();
    expect(find.text('Rien de prévu ce jour-là'), findsOneWidget);
    await tester.tap(find.text('PROCHAINE SORTIE · LUN. 30 NOV.'));
    await tester.pumpAndSettle();
    expect(find.text('Lundi 30 nov.'), findsOneWidget);

    // La souris qui s'arrête sur une case du mois sélectionne son jour…
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(5, 5));
    await mouse.moveTo(tester.getCenter(find.text('Cendres').first));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Lundi 30 nov.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Samedi 28 nov.'), findsOneWidget);

    // … mais un simple passage, en allant vers le panneau, ne change rien.
    await mouse.moveTo(tester.getCenter(find.text('24')));
    await tester.pump(const Duration(milliseconds: 50));
    await mouse.moveTo(tester.getCenter(find.text('25')));
    await tester.pump(const Duration(milliseconds: 50));
    await mouse.moveTo(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Samedi 28 nov.'), findsOneWidget);

    // Un jour du mois voisin ne se sélectionne qu'au clic : au survol, la
    // grille changeait de mois sous la souris.
    await mouse.moveTo(tester.getCenter(find.text('Halcyon').first));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Novembre 2026'), findsOneWidget);
    expect(find.text('Samedi 28 nov.'), findsOneWidget);
  });

  testWidgets('tablette étroite (720 px) rend Programme et Mois sans débordement',
      (tester) async {
    final provider = await _loadedProvider();
    addTearDown(provider.dispose);

    await tester.pumpWidget(_wrap(
      tester,
      provider: provider,
      size: const Size(720, 800),
      child: const CalendarScreen(embedded: true),
    ));
    await tester.pumpAndSettle();
    expect(find.text('À venir'), findsOneWidget);

    await tester.tap(find.text('Mois'));
    await tester.pumpAndSettle();
    expect(find.text('Novembre 2026'), findsOneWidget);
  });

  testWidgets('TV affiche la vue Affiche (hero + rangées)', (tester) async {
    final provider = await _loadedProvider();
    addTearDown(provider.dispose);

    await tester.pumpWidget(_wrap(
      tester,
      provider: provider,
      size: const Size(1280, 720),
      isTv: true,
      child: const CalendarScreen(embedded: true),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Cendres'), findsWidgets);
    expect(find.text('Cette semaine'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -320));
    await tester.pump();
    expect(find.text('La semaine prochaine'), findsOneWidget);
  });

  testWidgets(
      'accueil « Cette semaine » et fiche « Suivre » + compte à rebours',
      (tester) async {
    final provider = await _loadedProvider();
    addTearDown(provider.dispose);
    final show = Media(
      id: 999,
      type: MediaType.show,
      title: 'Nouvelle Série',
      duration: 0,
      tmdbId: 42,
      createdAt: DateTime(2026, 11, 1),
    );
    var opened = 0;

    await tester.pumpWidget(_wrap(
      tester,
      provider: provider,
      size: const Size(1280, 800),
      child: SingleChildScrollView(
        child: Column(
          children: [
            const HomeCalendarRow(),
            FollowShowButton(show: show),
            MediaCountdown(
              now: DateTime(2026, 11, 27),
              model: const CountdownModel(
                kind: CountdownKind.next,
                label: 'Prochain épisode',
                target: '2026-12-03',
                caption: 'Saison 2 · Épisode 10',
              ),
              onOpenCalendar: () => opened++,
              calendarNote: 'Suivie car vous la regardez',
            ),
          ],
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Cette semaine'), findsOneWidget);
    expect(find.text('Tout voir'), findsOneWidget);
    // Les sorties de la semaine sont les affiches partagées de l'accueil
    // (survol, focus, fiche au clic), le jour en pastille sur l'affiche.
    expect(find.byType(PosterCard), findsWidgets);
    expect(find.text('Aujourd’hui'), findsWidgets);

    await tester.tap(find.text('Suivre'));
    await tester.pump();
    expect(find.text('Suivie'), findsOneWidget);
    expect(NoticeBench.message, 'Ajoutée au calendrier');

    await tester.tap(find.text('Voir dans le calendrier'));
    await tester.pump();
    expect(opened, 1);

    await tester.tap(find.text('Tout voir'));
    await tester.pump();
    expect(provider.openTabVersion, 1);
  });
}
