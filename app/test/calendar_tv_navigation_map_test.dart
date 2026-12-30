import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/providers/calendar_provider.dart';
import 'package:onyx/screens/calendar/calendar_screen.dart';
import 'package:onyx/screens/shell/shell_header_zone.dart';
import 'package:onyx/screens/shell/shell_tab_stack.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/nav/tv_nav_engine.dart';
import 'package:onyx/widgets/global/glass_chrome.dart';
import 'package:provider/provider.dart';

import 'support/tv_nav_harness.dart';

/// La carte de navigation de l'onglet « À venir » sur un téléviseur : « depuis
/// X, telle flèche amène en Y », pour les deux systèmes de navigation.
///
/// Le banc pose le vrai [CalendarScreen] sous l'en-tête du shell, comme
/// `MainShell` : la zone de l'en-tête ([ShellHeaderZone]) par-dessus la pile
/// des onglets ([ShellTabStack]). Avant, le bandeau était la seule section
/// d'un `TvRegion.sections` : le focus n'en sortait ni vers les rangées ni
/// vers les onglets.

/// Trois sorties cette semaine, deux la suivante, deux plus tard. « A3 » est
/// une série demandée : c'est elle que le bandeau annonce.
class _Server extends ApiClient {
  static Map<String, dynamic> _episode(
          String date, int tmdb, String title, String source) =>
      {
        'id': 'tv:$tmdb:s1e1',
        'kind': 'show',
        'source': source,
        'tmdb_id': tmdb,
        'media_id': 0,
        'episode_media_id': 0,
        'title': title,
        'air_date': date,
        'season_number': 1,
        'episode_number': 1,
        'episode_name': '',
        'episode_type': '',
        'release_type': '',
        'poster_url': '',
        'backdrop_url': '',
        'still_url': '',
        'ready': false,
      };

  @override
  Future<CalendarFeed?> getCalendar({
    required DateTime from,
    required DateTime to,
    required DateTime today,
  }) async =>
      CalendarFeed.fromJson({
        'from': '2026-10-01',
        'to': '2027-05-26',
        'today': '2026-11-27',
        'entries': [
          _episode('2026-11-27', 1, 'A1', 'watching'),
          _episode('2026-11-28', 2, 'A2', 'followed'),
          _episode('2026-11-29', 3, 'A3', 'request'),
          _episode('2026-12-05', 4, 'B1', 'watching'),
          _episode('2026-12-06', 5, 'B2', 'followed'),
          _episode('2026-12-20', 6, 'C1', 'watching'),
          _episode('2026-12-21', 7, 'C2', 'followed'),
        ],
        'followed': const <Object>[],
      });
}

const _tabs = <String, String>{'home': 'Accueil', 'calendar': 'À venir'};

/// L'en-tête par-dessus l'onglet « À venir », comme `MainShell` les pose sur
/// un téléviseur.
class _Shell extends StatefulWidget {
  const _Shell();

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  final FocusNode _header = FocusNode(
    debugLabel: 'shell-header',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final Map<String, FocusNode> _tabNodes = {
    for (final tab in _tabs.keys) tab: FocusNode(debugLabel: 'nav-tab-$tab'),
  };

  @override
  void dispose() {
    for (final node in _tabNodes.values) {
      node.dispose();
    }
    _header.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: ShellTabStack(
              selected: 'calendar',
              mounted: const {'calendar'},
              tabs: const {
                'home': SizedBox.shrink(),
                'calendar': CalendarScreen(embedded: true),
              },
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ShellHeaderZone(
              focusNode: _header,
              // Ce que fait `MainShell._headerEntry`.
              entryFor: (landed) => _tabNodes.values.contains(landed)
                  ? _tabNodes['calendar']
                  : null,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final MapEntry(key: tab, value: label) in _tabs.entries)
                    GlassNavTab(
                      label: label,
                      selected: tab == 'calendar',
                      focusNode: _tabNodes[tab],
                      onTap: () {},
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String? _labelOf(FocusNode node) {
  final context = node.context;
  if (context == null) return null;
  final tab = context.findAncestorWidgetOfExactType<GlassNavTab>();
  return tab?.label ?? focusedLabelOf(node);
}

String? _focused() {
  final node = FocusManager.instance.primaryFocus;
  return node == null ? null : _labelOf(node);
}

Future<void> _focusOn(WidgetTester tester, String label) async {
  final node = FocusManager.instance.rootScope.traversalDescendants.firstWhere(
    (node) => node.context != null && _labelOf(node) == label,
  );
  node.requestFocus();
  await TvNavHarness.settle(tester);
  await tester.pumpAndSettle();
  expect(_focused(), label, reason: 'point de départ');
}

const _up = TraversalDirection.up;
const _down = TraversalDirection.down;
const _left = TraversalDirection.left;
const _right = TraversalDirection.right;

/// Le premier bouton du bandeau : la sortie annoncée n'est pas encore là.
const _play = 'Revoir l’épisode précédent';

typedef _Step = ({String from, TraversalDirection direction, String to});

void main() {
  TvNavHarness.forEachEngine((engine) {
    Future<TvNavHarness> pump(WidgetTester tester) async {
      final provider =
          CalendarProvider(_Server(), clock: DateTime(2026, 11, 27));
      await provider.load();
      addTearDown(provider.dispose);
      final harness = await TvNavHarness.pump(
        tester,
        const _Shell(),
        engine: engine,
        around: (app) => ChangeNotifierProvider<CalendarProvider>.value(
          value: provider,
          child: app,
        ),
      );
      await tester.pumpAndSettle();
      return harness;
    }

    // Bas depuis l'onglet affiché entre dans la page par le bandeau. Sous
    // dpad, par son bouton le plus proche : les boutons du bandeau sont de
    // Material, et rien n'y marque une entrée (comme sur l'accueil).
    final entry = engine == TvNavEngine.dpad ? 'Fiche' : _play;

    final steps = <_Step>[
      (from: 'À venir', direction: _down, to: entry),
      // Les deux boutons du bandeau, sans en sortir par la gauche.
      (from: _play, direction: _right, to: 'Fiche'),
      (from: 'Fiche', direction: _left, to: _play),
      // Du bandeau aux rangées : c'est le pas qui manquait.
      (from: _play, direction: _down, to: 'A1'),
      (from: 'Fiche', direction: _down, to: 'A1'),
      // Une rangée se parcourt affiche à affiche.
      (from: 'A1', direction: _right, to: 'A2'),
      (from: 'A2', direction: _left, to: 'A1'),
      // D'une rangée à l'autre, par la première affiche (ADR-0113).
      (from: 'A2', direction: _down, to: 'B1'),
      (from: 'B2', direction: _down, to: 'C1'),
      (from: 'C2', direction: _up, to: 'B1'),
      (from: 'B2', direction: _up, to: 'A1'),
      // Et retour : la première rangée rend le bandeau, le bandeau l'onglet.
      (from: 'A1', direction: _up, to: _play),
      (from: _play, direction: _up, to: 'À venir'),
    ];

    for (final step in steps) {
      testWidgets(
          'depuis « ${step.from} », ${step.direction.name} amène sur '
          '« ${step.to} »', (tester) async {
        final harness = await pump(tester);
        await _focusOn(tester, step.from);
        await harness.press(step.direction);
        await tester.pumpAndSettle();
        expect(_focused(), step.to);
      });
    }

    testWidgets(
        'descendre jusqu’à la dernière rangée puis remonter ramène aux '
        'onglets, la page revenue en haut', (tester) async {
      final harness = await pump(tester);
      await _focusOn(tester, 'À venir');
      final seen = <String?>[];
      for (final direction in const [_down, _down, _down, _down]) {
        await harness.press(direction);
        await tester.pumpAndSettle();
        seen.add(_focused());
      }
      expect(seen, [entry, 'A1', 'B1', 'C1']);

      seen.clear();
      for (final direction in const [_up, _up, _up, _up]) {
        await harness.press(direction);
        await tester.pumpAndSettle();
        seen.add(_focused());
      }
      // Le bandeau rend son entrée : son premier bouton avec l'ancien
      // système, celui qu'on y avait quitté sous dpad.
      expect(seen, ['B1', 'A1', entry, 'À venir']);
      final page = tester.state<ScrollableState>(find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first);
      expect(page.position.pixels, 0,
          reason: 'le bandeau se revoit en entier, pas seulement son bouton');
    });
  });
}
