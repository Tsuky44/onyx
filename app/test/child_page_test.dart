import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/remote_control.dart';
import 'package:onyx/providers/library_provider.dart';
import 'package:onyx/screens/settings/pages/child_page.dart';
import 'package:onyx/screens/settings/settings_categories.dart';
import 'package:onyx/screens/settings/settings_search.dart';
import 'package:onyx/screens/settings/settings_sections.dart';
import 'package:onyx/screens/settings/widgets/child/child_title_picker.dart';
import 'package:onyx/screens/settings/widgets/child/screen_time_card.dart';
import 'package:onyx/screens/settings/widgets/child/screen_time_text.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/notice_bench.dart';

/// La page d'un enfant, chez son parent
/// (ADR 2026-12-18-fytroz-la-page-de-l-enfant).

const _lea = AccountRef(id: 3, username: 'lea');

final _now = DateTime(2026, 12, 18, 18, 30);

Media _media(int id, String title, {MediaType type = MediaType.movie}) => Media(
      id: id,
      type: type,
      title: title,
      duration: 0,
      createdAt: DateTime(2026),
    );

ChildPage _page({
  ScreenTime screenTime = const ScreenTime(),
  bool selectionOnly = false,
  int maxAge = 10,
  List<ChildTitle> titles = const [],
}) =>
    ChildPage(
      id: 3,
      username: 'lea',
      maxAge: maxAge,
      selectionOnly: selectionOnly,
      screenTime: screenTime,
      titles: titles,
    );

/// Un serveur qui applique ce qu'on lui envoie, et le rend.
class _Api extends ApiClient {
  _Api(this.page, {this.devices = const []});

  ChildPage page;
  List<RemoteDevice> devices;
  Exception? failure;

  final given = <int>[];
  final rules = <ScreenRules>[];
  final views = <(int, bool)>[];
  final cleared = <(int, int)>[];
  final marked = <(int, ChildTitleMark)>[];

  /// Ce que le parent voit du serveur.
  List<String> movies = const [];
  List<Media> shows = const [];

  @override
  Future<List<HomeMediaItem>> getMovies() async => [
        for (final (i, title) in movies.indexed)
          HomeMediaItem.fromJson({
            'id': 100 + i,
            'type': 'movie',
            'title': title,
            'duration': 6000,
          }),
      ];

  @override
  Future<List<Media>> getShows() async => shows;

  @override
  Future<ChildPage> getChildPage(int childId) async =>
      failure == null ? page : throw failure!;

  @override
  Future<ChildPage> giveChildTime(int childId, int minutes) async {
    given.add(minutes);
    return page = _page(
      screenTime: ScreenTime(remaining: Duration(minutes: minutes)),
    );
  }

  @override
  Future<ChildPage> setChildScreenTime(int childId, ScreenRules sent) async {
    if (failure != null) throw failure!;
    rules.add(sent);
    return page = _page(screenTime: ScreenTime(rules: sent));
  }

  @override
  Future<ChildPage> setChildView(int childId,
      {required int maxAge, required bool selectionOnly}) async {
    views.add((maxAge, selectionOnly));
    return page = _page(maxAge: maxAge, selectionOnly: selectionOnly);
  }

  @override
  Future<TitleChildren> setTitleForChild(int mediaId, int childId,
      {required ChildTitleMark? mark}) async {
    if (failure != null) throw failure!;
    if (mark == null) {
      cleared.add((mediaId, childId));
    } else {
      marked.add((mediaId, mark));
    }
    page = _page(titles: [
      if (mark != null)
        ChildTitle(
          media: [
            for (final item in await getMovies()) item.media,
            ...shows,
          ].firstWhere((media) => media.id == mediaId),
          hidden: mark == ChildTitleMark.hidden,
          by: 'maman',
          at: _now,
        ),
      for (final title in page.titles)
        if (title.media.id != mediaId) title,
    ]);
    return const TitleChildren();
  }

  @override
  Future<List<RemoteDevice>> listRemoteDevices({bool children = false}) async =>
      children ? devices : const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    NoticeBench.reset();
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> show(WidgetTester tester, Widget child, {ApiClient? api}) async {
    tester.view.physicalSize = const Size(1300, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = api ?? ApiClient();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: client),
        ChangeNotifierProvider(create: (_) => LibraryProvider(client)),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, _Api api) =>
      show(tester, const ChildSettingsPage(child: _lea), api: api);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('le temps d’écran', () {
    testWidgets('« Laisser encore » accorde du temps', (tester) async {
      final api = _Api(_page(
        screenTime: const ScreenTime(
          over: ScreenTimeOver.day,
          remaining: Duration.zero,
        ),
      ));
      await open(tester, api);

      expect(find.text('Temps du jour écoulé'), findsOneWidget);
      await tap(tester, find.text('Laisser encore 30 min'));
      expect(api.given, [30]);
      expect(find.text('Encore 30 min'), findsOneWidget);
    });

    testWidgets('« Tous les jours » règle les sept jours d’un coup',
        (tester) async {
      final api = _Api(_page());
      await open(tester, api);

      expect(find.text('Sans limite aujourd’hui'), findsOneWidget);
      expect(find.textContaining('Laisser encore'), findsNothing,
          reason: 'sans limite, il n’y a rien à prolonger');

      await tap(tester, find.text('Tous les jours'));
      await tap(tester, find.text('1 h 30'));
      await tap(tester, find.text('20:30'));
      await tap(tester, find.text('Enregistrer'));

      expect(api.rules.single.days,
          List.filled(7, const DayRule(minutes: 90, bedtime: '20:30')));
      expect(find.text('1 h 30 · coucher 20:30'), findsOneWidget);
    });

    testWidgets('un jour se règle seul, et un jour sans écran n’a pas d’heure '
        'de coucher', (tester) async {
      final api = _Api(_page(
        screenTime: ScreenTime(
            rules: ScreenRules.none.withDays(
                const [0, 1, 2, 3, 4, 5, 6], const DayRule(minutes: 60))),
      ));
      await open(tester, api);

      expect(find.text('Samedi'), findsNothing);
      await tap(tester, find.text('Régler jour par jour'));
      await tap(tester, find.text('Samedi'));
      expect(find.text('Coucher'), findsOneWidget);
      await tap(tester, find.text('Pas d’écran'));
      expect(find.text('Coucher'), findsNothing);
      await tap(tester, find.text('Enregistrer'));

      final days = api.rules.single.days;
      expect(days[5].minutes, 0);
      expect(days[4].minutes, 60);
      expect(find.text('Selon le jour'), findsOneWidget);
    });

    testWidgets('la semaine se limite, puis se libère', (tester) async {
      final api = _Api(_page());
      await open(tester, api);

      await tap(tester, find.text('Par semaine'));
      await tap(tester, find.text('7 h'));
      expect(api.rules.single.weekMinutes, 420);

      await tap(tester, find.text('Par semaine'));
      await tap(tester, find.text('Annuler'));
      expect(api.rules, hasLength(1), reason: 'annuler ne retire pas la limite');

      await tap(tester, find.text('Par semaine'));
      // La dernière : celle du dialogue, posé par-dessus la page.
      await tap(tester, find.text('Sans limite').last);
      expect(api.rules.last.weekMinutes, isNull);
    });

    testWidgets('un réglage refusé se dit, et rien ne change', (tester) async {
      final api = _Api(_page());
      await open(tester, api);
      api.failure = Exception('hors ligne');

      await tap(tester, find.text('Par semaine'));
      await tap(tester, find.text('7 h'));
      expect(NoticeBench.shown, isNotNull);
      expect(find.text('7 h'), findsNothing);
    });

    testWidgets('un serveur à une autre heure est signalé', (tester) async {
      Widget card(String serverTime) => ScreenTimeCard(
            time: ScreenTime(serverTime: serverTime),
            now: _now,
            onGive: (_) {},
          );
      await show(tester, card('17:30'));
      expect(find.textContaining('Le serveur croit qu’il est 17:30'),
          findsOneWidget);
      await show(tester, card('18:29'));
      expect(find.textContaining('Le serveur croit'), findsNothing);
    });

    test('l’écart d’heure se compte par le plus court autour de minuit', () {
      final midnight = DateTime(2026, 12, 18, 0, 2);
      expect(const ScreenTime(serverTime: '23:58').clockDiffers(midnight),
          isFalse);
      expect(const ScreenTime(serverTime: '23:02').clockDiffers(midnight),
          isTrue);
      expect(const ScreenTime().clockDiffers(midnight), isFalse,
          reason: 'sans heure du serveur, rien à comparer');
    });

    test('la reprise se dit aujourd’hui, demain, ou à sa date', () {
      String? label(DateTime? at) =>
          screenTimeResumeLabel(ScreenTime(resumesAt: at), now: _now);
      expect(label(DateTime(2026, 12, 18, 20)), startsWith('Reprend à'));
      expect(label(DateTime(2026, 12, 19, 6)), startsWith('Reprend demain à'));
      expect(label(DateTime(2026, 12, 21, 6)), contains('lundi'));
      expect(label(null), isNull);
    });

    test('une raison inconnue arrête quand même', () {
      expect(ScreenTimeOver.parse(''), isNull);
      expect(ScreenTimeOver.parse('week'), ScreenTimeOver.week);
      expect(ScreenTimeOver.parse('une nouvelle règle'), isNotNull);
    });
  });

  group('ce qu’il voit', () {
    testWidgets('la sélection seulement remplace l’âge', (tester) async {
      final api = _Api(_page());
      await open(tester, api);

      expect(find.text('Titres conseillés jusqu’à'), findsOneWidget);
      await tap(tester, find.text('12 ans'));
      expect(api.views.single, (12, false));

      await tap(tester, find.byType(Switch));
      expect(api.views.last, (12, true),
          reason: 'l’âge est gardé pour le jour où elle s’arrête');
      expect(find.text('Titres conseillés jusqu’à'), findsNothing);
    });

    testWidgets('ajoutés et cachés se défont depuis la page', (tester) async {
      final api = _Api(_page(titles: [
        ChildTitle(media: _media(7, 'Totoro'), by: 'maman', at: _now),
        ChildTitle(
            media: _media(8, 'Alien'), hidden: true, by: '', at: _now, age: 16),
      ]));
      await open(tester, api);

      expect(find.textContaining('Ajouté par maman'), findsOneWidget);
      expect(find.textContaining('Caché par un parent'), findsOneWidget);
      await tap(tester, find.byTooltip('Ne plus cacher'));
      expect(api.cleared, [(8, 3)]);
      expect(find.text('Alien'), findsNothing);
      expect(find.text('Totoro'), findsOneWidget);
    });
  });

  group('« Ajouter » cherche des titres à cocher', () {
    Finder row(String title) => find.descendant(
        of: find.byType(ChildTitlePicker),
        matching: find.widgetWithText(SettingsTile, title));

    bool checked(WidgetTester tester, String title) => tester
        .widget<Checkbox>(
            find.descendant(of: row(title), matching: find.byType(Checkbox)))
        .value!;

    Future<_Api> pick(WidgetTester tester,
        {List<ChildTitle> titles = const []}) async {
      final api = _Api(_page(titles: titles))
        ..movies = ['Totoro', 'Ponyo', 'Alien']
        ..shows = [_media(200, 'Pokémon', type: MediaType.show)];
      await open(tester, api);
      await tap(tester, find.text('Ajouter'));
      return api;
    }

    testWidgets('un film et une série s’ajoutent sans quitter la page',
        (tester) async {
      final api = await pick(tester);
      expect(row('Totoro'), findsOneWidget,
          reason: 'sans recherche, les derniers ajouts du serveur');

      await tester.enterText(find.byType(TextField), 'po');
      await tester.pumpAndSettle();
      expect(row('Totoro'), findsNothing);
      await tap(tester, row('Ponyo'));
      await tap(tester, row('Pokémon'));

      expect(api.marked,
          [(101, ChildTitleMark.added), (200, ChildTitleMark.added)]);
      expect(checked(tester, 'Ponyo'), isTrue);
      expect(find.text('2 titres ajoutés'), findsOneWidget);

      await tap(tester, find.text('Terminé'));
      expect(find.byType(ChildTitlePicker), findsNothing);
      expect(find.text('Ponyo'), findsOneWidget,
          reason: 'la page a suivi derrière le panneau');
      expect(find.text('Pokémon'), findsOneWidget);
    });

    testWidgets('un titre déjà ajouté est coché, et se décoche',
        (tester) async {
      final api = await pick(tester, titles: [
        ChildTitle(media: _media(100, 'Totoro'), by: 'maman', at: _now),
      ]);
      expect(checked(tester, 'Totoro'), isTrue);
      expect(checked(tester, 'Ponyo'), isFalse);

      await tap(tester, row('Totoro'));
      expect(api.cleared, [(100, 3)]);
      expect(checked(tester, 'Totoro'), isFalse);
    });

    testWidgets('décocher un titre qui était caché le recache',
        (tester) async {
      final api = await pick(tester, titles: [
        ChildTitle(
            media: _media(102, 'Alien'), hidden: true, by: 'maman', at: _now),
      ]);
      expect(checked(tester, 'Alien'), isFalse);

      await tap(tester, row('Alien'));
      await tap(tester, row('Alien'));
      expect(api.marked,
          [(102, ChildTitleMark.added), (102, ChildTitleMark.hidden)]);
    });

    testWidgets('un ajout refusé se dit, et la case revient', (tester) async {
      final api = await pick(tester);
      api.failure = Exception('hors ligne');

      await tap(tester, row('Ponyo'));
      expect(NoticeBench.shown, isNotNull);
      expect(checked(tester, 'Ponyo'), isFalse);
    });
  });

  testWidgets('seuls les appareils de cet enfant sont là', (tester) async {
    await open(
      tester,
      _Api(_page(), devices: const [
        RemoteDevice(
            id: 6,
            name: 'Tablette',
            client: 'Android 1.4.2',
            reachable: false,
            child: _lea),
        RemoteDevice(
            id: 7,
            name: 'Console',
            client: 'Android 1.4.2',
            reachable: true,
            child: AccountRef(id: 4, username: 'tom')),
        RemoteDevice(
            id: 4, name: 'Salon', client: 'Android TV 1.4.2', reachable: true),
      ]),
    );

    expect(find.text('Tablette'), findsOneWidget);
    expect(find.text('Onyx n’y est pas ouvert'), findsOneWidget);
    expect(find.text('Console'), findsNothing);
    expect(find.text('Salon'), findsNothing);
  });

  testWidgets('une page qui ne se charge pas le dit', (tester) async {
    final request = RequestOptions(path: '/');
    final api = _Api(_page())
      ..failure = DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 404));
    await open(tester, api);

    expect(find.byType(ScreenTimeCard), findsNothing);
    expect(find.textContaining('trop ancien'), findsOneWidget);
  });

  group('« Mes enfants » dans les paramètres', () {
    test('n’existe que pour un parent, avec une page par enfant', () {
      bool has(List<SettingsCategory> categories) =>
          categories.any((c) => c.id == SettingsSections.children);
      expect(has(settingsCategoriesFor(const Permissions())), isFalse);

      final categories = settingsCategoriesFor(const Permissions(), children: [
        _lea,
        const AccountRef(id: 4, username: 'tom'),
      ]);
      expect(has(categories), isTrue);
      final children =
          categories.firstWhere((c) => c.id == SettingsSections.children);
      expect(children.admin, isFalse,
          reason: 'un parent n’a besoin d’aucun droit');
      expect(children.sections.map((s) => s.label), ['lea', 'tom']);
      expect(children.opens(SettingsSections.child(4)), isTrue);
    });

    test('le temps d’écran se cherche, chez un parent seulement', () {
      List<String> hits(List<AccountRef> children) {
        final categories =
            settingsCategoriesFor(const Permissions(), children: children);
        final index =
            buildSettingsSearchIndex(categories, const Permissions());
        return [
          for (final hit in searchSettings(index, 'temps ecran')) hit.section,
        ];
      }

      expect(hits(const [_lea]), contains(SettingsSections.children));
      expect(hits(const []), isNot(contains(SettingsSections.children)));
    });
  });
}
