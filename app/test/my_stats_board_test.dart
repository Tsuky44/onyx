import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/settings/my_stats/my_stats_controller.dart';
import 'package:onyx/screens/settings/my_stats/stats_deck.dart';
import 'package:onyx/screens/settings/my_stats/stats_habits_card.dart';
import 'package:onyx/screens/settings/my_stats/stats_hero_card.dart';
import 'package:onyx/screens/settings/my_stats/stats_parts.dart';
import 'package:onyx/screens/settings/my_stats/stats_progress_card.dart';
import 'package:onyx/screens/settings/my_stats/stats_records_card.dart';
import 'package:onyx/screens/settings/my_stats/stats_table.dart';
import 'package:onyx/screens/settings/my_stats/stats_taste_card.dart';
import 'package:onyx/screens/settings/my_stats/stats_titles_card.dart';
import 'package:onyx/screens/settings/my_stats/stats_toolbar.dart';
import 'package:onyx/screens/settings/pages/my_stats_page.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/theme/app_theme.dart';
import 'package:onyx/tv/nav/tv_region.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'my_stats_samples.dart';
import 'support/tv_nav_harness.dart';

/// « Mes stats » en mosaïque : les cartes remplissent la page et se filtrent
/// entre elles (ADR 2027-01-02-fytroz-mes-stats-en-mosaique).
class _FakeApi extends ApiClient {
  final calls = <({int days, bool allTime})>[];

  @override
  String get baseUrl => 'http://maison.local';

  @override
  Future<PlaybackStats> getMyPlaybackStats(
      {int days = 30, bool allTime = false}) async {
    calls.add((days: days, allTime: allTime));
    return sampleStats(days: days, allTime: allTime);
  }
}

Widget _page({required bool wide}) => SettingsLayout(
      isWide: wide,
      openSection: (_) {},
      child: const MyStatsPage(),
    );

Future<_FakeApi> _pump(WidgetTester tester, Size size,
    {double textScale = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final api = _FakeApi();
  await api.initialize();
  await tester.pumpWidget(Provider<ApiClient>.value(
    value: api,
    child: MaterialApp(
      theme: AppTheme.dark,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(body: _page(wide: size.width >= 900)),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

/// Le grand total, tel qu'affiché.
String _total(WidgetTester tester) => tester
    .widget<Text>(find
        .descendant(
            of: find.byType(StatsHeroCard),
            matching: find.descendant(
                of: find.byType(StatsCount), matching: find.byType(Text)))
        .first)
    .data!;

Finder _tile(String title) => find.descendant(
    of: find.byType(StatsTitlesCard), matching: find.text(title));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // La vraie police : celle des tests est deux fois plus large, et c'est la
  // place du texte que ces tests mesurent.
  setUpAll(() async {
    final manrope = FontLoader('Manrope');
    for (final weight in const [400, 500, 600, 700, 800]) {
      final bytes = File('assets/fonts/Manrope-$weight.ttf').readAsBytesSync();
      manrope.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await manrope.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  for (final size in const [
    Size(1672, 1040),
    Size(1192, 860),
    Size(1032, 680),
  ]) {
    testWidgets(
        'sur ordinateur, les cartes s’alignent en bas et remplissent la page '
        '(${size.width.round()} × ${size.height.round()})', (tester) async {
      await _pump(tester, size);

      final bottom = size.height - 20;
      final last = size.width > 1500 ? StatsRecordsCard : StatsTasteCard;
      for (final card in [StatsTitlesCard, StatsProgressCard, last]) {
        expect(tester.getRect(find.byType(card)).bottom, closeTo(bottom, 0.5),
            reason: '$card');
      }
      expect(tester.getRect(find.byType(StatsHeroCard)).bottom,
          closeTo(tester.getRect(find.byType(StatsHabitsCard)).bottom, 0.5));
      expect(tester.getRect(find.byType(last)).right,
          closeTo(size.width - 20, 0.5));
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, scale) in const [
    (Size(390, 844), 1.0),
    (Size(320, 640), 1.0),
    (Size(390, 844), 1.5),
    (Size(820, 1180), 1.0),
    (Size(820, 1180), 1.5),
    (Size(1192, 860), 1.5),
  ]) {
    testWidgets(
        'rien ne déborde en ${size.width.round()} de large, texte × $scale',
        (tester) async {
      await _pump(tester, size, textScale: scale);
      expect(tester.takeException(), isNull);
      for (final option in ['Semaine', 'Classement', 'Lectures']) {
        final button = find.widgetWithText(SettingsSegmentButton, option);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: option);
      }
    });
  }

  testWidgets('choisir un titre filtre la page, sans déplacer les cartes',
      (tester) async {
    await _pump(tester, const Size(1192, 860));
    final before = _total(tester);
    final place = tester.getRect(find.byType(StatsHeroCard));

    await tester.tap(_tile('You'));
    await tester.pumpAndSettle();

    expect(_total(tester), isNot(before));
    expect(find.widgetWithText(StatsPill, 'You'), findsOneWidget);
    expect(find.text('Ouvrir la fiche'), findsOneWidget);
    expect(tester.getRect(find.byType(StatsHeroCard)), place);

    // Un second titre s'ajoute au premier.
    await tester.tap(_tile('Dune'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(StatsPill, 'Dune'), findsOneWidget);
    expect(find.text('Ouvrir la fiche'), findsNothing);

    await tester.tap(find.text('Tout effacer'));
    await tester.pumpAndSettle();
    expect(_total(tester), before);
  });

  testWidgets('glisser sur les barres choisit une plage de jours',
      (tester) async {
    await _pump(tester, const Size(1192, 860));
    final card = tester.getRect(find.byType(StatsHeroCard));
    final drag = await tester.startGesture(
        Offset(card.left + 200, card.bottom - 60),
        kind: PointerDeviceKind.mouse);
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(25, 0));
      await tester.pump();
    }
    await drag.up();
    await tester.pumpAndSettle();

    final pill = tester.widget<StatsPill>(find.byType(StatsPill).at(2));
    expect(pill.label, contains(' au '));
    expect(pill.removes, isTrue);
  });

  testWidgets('survoler un titre met sa part en lumière et dit son temps',
      (tester) async {
    await _pump(tester, const Size(1192, 860));
    final total = _total(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_tile('You')));
    await tester.pumpAndSettle();

    expect(find.text('Part'), findsOneWidget);
    expect(_total(tester), total, reason: 'le survol ne filtre pas');

    await mouse.moveTo(const Offset(400, 4));
    await tester.pumpAndSettle();
    expect(find.text('Part'), findsNothing);
  });

  testWidgets('« Rejouer » va jusqu’au bout et rend la page', (tester) async {
    await _pump(tester, const Size(1192, 860));
    final total = _total(tester);
    await tester.tap(find.text('Rejouer'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Arrêter'), findsOneWidget);
    expect(find.textContaining('Lecture de la période'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Rejouer'), findsOneWidget);
    expect(_total(tester), total);
  });

  testWidgets(
      'un record ouvre « Depuis le début », les tableaux remplacent '
      'les cartes', (tester) async {
    final api = await _pump(tester, const Size(1672, 1040));
    await tester.tap(find.text('Depuis mon arrivée'));
    await tester.pumpAndSettle();
    expect(api.calls.last.allTime, isTrue);

    await tester.tap(find.byIcon(Icons.table_rows_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(StatsTable), findsOneWidget);
    expect(find.byType(StatsHeroCard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chaque cible a un nom, sur un téléphone', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const Size(390, 3200));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  test('changer de période garde les titres choisis, pas les jours', () {
    final month = sampleStats(), week = sampleStats(days: 7);
    final controller = MyStatsController(month, month.personal!.sessions!);
    addTearDown(controller.dispose);
    controller
      ..toggle(StatsAxis.title, {controller.deck.ranked.first})
      ..pin(StatsFilter({
        StatsAxis.day: [3],
      }));
    final title = controller.deck.titles[controller.deck.ranked.first].title;

    controller.show(week, week.personal!.sessions!);

    expect(controller.pins[StatsAxis.day], isNull);
    final kept = controller.pins[StatsAxis.title];
    if (controller.deck.ranked
        .any((t) => controller.deck.titles[t].title == title)) {
      expect(kept!.map((t) => controller.deck.titles[t].title), [title]);
    } else {
      expect(kept, isNull);
    }
  });

  TvNavHarness.forEachEngine((engine) {
    testWidgets('à la télécommande, on traverse les cartes et OK filtre',
        (tester) async {
      final api = _FakeApi();
      await api.initialize();
      final nav = await TvNavHarness.pump(
        tester,
        Scaffold(
          body: TvRegion.panes(
            child: Row(children: [
              const SizedBox(width: 248),
              Expanded(child: TvRegion.pane(child: _page(wide: true))),
            ]),
          ),
        ),
        engine: engine,
        around: (app) => Provider<ApiClient>.value(value: api, child: app),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Pas de tableaux de loin.
      expect(find.byIcon(Icons.table_rows_rounded), findsNothing);

      bool inside<T extends Widget>() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<T>() !=
          null;

      FocusManager.instance.rootScope.traversalDescendants
          .firstWhere((node) =>
              node.context
                  ?.findAncestorWidgetOfExactType<SettingsSegmentButton>()
                  ?.label ==
              'Temps')
          .requestFocus();
      await TvNavHarness.settle(tester);
      for (var i = 0;
          i < 4 && !inside<StatsHeroCard>() && !inside<StatsHabitsCard>();
          i++) {
        await nav.press(TraversalDirection.down);
      }
      expect(inside<StatsHeroCard>() || inside<StatsHabitsCard>(), isTrue);
      for (var i = 0; i < 6 && !inside<StatsTitlesCard>(); i++) {
        await nav.press(TraversalDirection.down);
        if (inside<StatsTitlesCard>() ||
            inside<StatsProgressCard>() ||
            inside<StatsTasteCard>()) {
          break;
        }
      }
      // Des onglets à la liste de la carte, puis d'une carte à l'autre.
      await nav.press(TraversalDirection.down);
      for (var i = 0; i < 8 && !inside<StatsProgressCard>(); i++) {
        await nav.press(inside<StatsTasteCard>()
            ? TraversalDirection.left
            : TraversalDirection.right);
      }
      expect(inside<StatsProgressCard>(), isTrue);

      await nav.select();
      await tester.pumpAndSettle();
      expect(find.text('Tout effacer'), findsOneWidget);
      expect(inside<StatsProgressCard>(), isTrue,
          reason: 'le focus reste sur la ligne choisie');
    });
  });
}
