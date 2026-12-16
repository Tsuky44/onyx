import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/requests/request_stage.dart';
import 'package:onyx/screens/requests/widgets/request_episode_group.dart';
import 'package:onyx/tv/tv_focus.dart';
import 'package:onyx/tv/tv_mode.dart';

/// Le bloc des épisodes d'une série, à la télécommande : l'en-tête est une
/// seule cible, avec l'anneau des téléviseurs, et OK le déplie.
void main() {
  const lines = [
    RequestEpisodeLine(
      season: 2,
      episode: 1,
      label: 'Téléchargement',
      phase: RequestEpisodePhase.downloading,
      state: RequestStepState.active,
      progress: 0.4,
    ),
    RequestEpisodeLine(
      season: 2,
      episode: 2,
      label: 'Disponible',
      phase: RequestEpisodePhase.arrived,
      state: RequestStepState.done,
      progress: 1,
    ),
  ];

  testWidgets('OK sur l’en-tête déplie les épisodes', (tester) async {
    await tester.pumpWidget(
      TvScope(
        isTv: true,
        child: MaterialApp(
          shortcuts: <ShortcutActivator, Intent>{
            ...WidgetsApp.defaultShortcuts,
            ...tvSelectShortcuts,
          },
          home: const Scaffold(
            body: SingleChildScrollView(
              child: RequestEpisodeGroup(lines: lines),
            ),
          ),
        ),
      ),
    );

    // Une seule cible : l'InkWell de l'en-tête ne compte pas pour un arrêt
    // de plus.
    expect(find.byType(TvFocusable), findsOneWidget);
    expect(find.text('Saison 2 · 2 épisodes'), findsOneWidget);
    expect(find.text('S02E01'), findsNothing);

    // La cible est celle de la carte, pas l'InkWell qu'elle enveloppe.
    tester
        .widget<TvFocusable>(find.byType(TvFocusable))
        .focusNode!
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.text('S02E01'), findsOneWidget);
    expect(find.text('S02E02'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
