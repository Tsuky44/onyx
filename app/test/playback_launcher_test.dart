import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/navigation/playback_launcher.dart';
import 'package:onyx/navigation/search_route_observer.dart';

/// Le seul point de départ des lectures : ici, ou ailleurs quand la
/// télécommande du téléphone pilote une télé (docs/telecommande-telephone.md).

class _Pushes extends NavigatorObserver {
  final List<String?> names = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      names.add(route.settings.name);
}

void main() {
  final realPlayer = PlaybackLauncher.buildPlayer;
  late _Pushes pushes;
  late List<PlaybackRequest> asked;

  setUp(() {
    pushes = _Pushes();
    asked = [];
    PlaybackLauncher.buildPlayer =
        (request) => Text('lecteur ${request.media}');
  });

  tearDown(() {
    PlaybackLauncher.elsewhere = null;
    PlaybackLauncher.buildPlayer = realPlayer;
  });

  Future<BuildContext> mount(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [pushes],
      home: Builder(builder: (c) {
        context = c;
        return const SizedBox();
      }),
    ));
    pushes.names.clear();
    return context;
  }

  testWidgets('sans télé pilotée, tout se lit ici, sous le nom du lecteur',
      (tester) async {
    final context = await mount(tester);
    unawaited(PlaybackLauncher.play(context, 'Dune', resumeAtSeconds: 90));
    await tester.pumpAndSettle();
    expect(pushes.names, [SearchRouteObserver.playerRouteName]);
    expect(find.text('lecteur Dune'), findsOneWidget);
  });

  testWidgets('une lecture partie ailleurs n’ouvre rien ici', (tester) async {
    final context = await mount(tester);
    PlaybackLauncher.elsewhere = (_, request) async {
      asked.add(request);
      return true;
    };
    await PlaybackLauncher.play(context, 'Dune', seasonNumber: 2);
    await tester.pumpAndSettle();
    expect(pushes.names, isEmpty);
    expect(asked.single.media, 'Dune');
    expect(asked.single.seasonNumber, 2);
  });

  testWidgets('refusée ailleurs, elle se lit ici', (tester) async {
    final context = await mount(tester);
    PlaybackLauncher.elsewhere = (_, request) async => false;
    unawaited(PlaybackLauncher.play(context, 'Dune'));
    await tester.pumpAndSettle();
    expect(pushes.names, [SearchRouteObserver.playerRouteName]);
  });

  testWidgets('« ici » ne demande jamais ailleurs', (tester) async {
    final context = await mount(tester);
    PlaybackLauncher.elsewhere = (_, request) async {
      asked.add(request);
      return true;
    };
    unawaited(PlaybackLauncher.playHere(Navigator.of(context), 'Dune',
        startPaused: true));
    await tester.pumpAndSettle();
    expect(asked, isEmpty);
    expect(pushes.names, [SearchRouteObserver.playerRouteName]);
  });
}
