import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/remote_playback.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/home_provider.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/widgets/global/remote_playback_banner.dart';
import 'package:onyx/widgets/global/remote_playback_dock_button.dart';
import 'package:onyx/widgets/global/remote_playback_notice.dart';
import 'package:onyx/widgets/global/remote_playback_slot.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sur un ordinateur, « En lecture sur un autre appareil » se range dans la
/// barre du haut (ADR 2026-12-05).
///
/// Demande de l'utilisateur : « quand je scrolle elle reste et est au-dessus
/// de tout ». Cinq pistes maquettées, choix : « Piste 1 » — la carte arrive
/// sur l'accueil, se range en pastille au premier défilement ou au bout de
/// quelques secondes, et la pastille la rouvre.

class _Api extends ApiClient {
  int fetches = 0;

  /// Posé avant la reprise : sa relecture ne répond jamais, et le test
  /// s'arrête à « la reprise vient d'être demandée », sans ouvrir le lecteur.
  bool holdNext = false;

  @override
  String get baseUrl => 'http://localhost:8080';

  @override
  Future<List<RemotePlayback>> getMyRemotePlaybacks() async {
    fetches++;
    if (holdNext) return Completer<List<RemotePlayback>>().future;
    return [
      RemotePlayback.tryParse({
        'session_id': 's1',
        'device_name': 'iPhone',
        'media_id': 7,
        'title': 'Le Gardien',
        'show_title': 'Phare Nord',
        'position_seconds': 1500,
        'duration_seconds': 2580,
        'media': {'id': 7, 'type': 'episode', 'title': 'Le Gardien'},
      })!,
    ];
  }
}

class _Auth extends AuthProvider {
  _Auth(super.api);
}

/// L'accueil d'un ordinateur dans sa coquille : la barre du haut avec la
/// pastille, la page qui défile, et la notification posée par-dessus. Sans
/// [slot], une coquille sans barre (tablette en portrait).
Widget _desktop(_Api api, ScrollController scroll, RemotePlaybackSlot? slot) {
  final page = Scaffold(
    body: Column(
      children: [
        const SizedBox(
          height: 56,
          child: Align(
            alignment: Alignment.centerRight,
            child: RemotePlaybackDockButton(),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              ListView(
                controller: scroll,
                children: [
                  for (var i = 0; i < 20; i++) const SizedBox(height: 120),
                ],
              ),
              Positioned(
                top: 8,
                right: 48,
                child: RemotePlaybackBanner.notice(scroll: scroll),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(api)),
      ChangeNotifierProvider(create: (_) => HomeProvider(api)),
    ],
    child:
        slot == null ? page : RemotePlaybackSlotScope(slot: slot, child: page),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late _Api api;
  late ScrollController scroll;
  late RemotePlaybackSlot slot;

  Future<void> open(WidgetTester tester, {bool withBar = true}) async {
    api = _Api();
    scroll = ScrollController();
    slot = RemotePlaybackSlot();
    addTearDown(scroll.dispose);
    addTearDown(slot.dispose);
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: _desktop(api, scroll, withBar ? slot : null),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(RemotePlaybackNotice), findsOneWidget);
    expect(find.text('Sur iPhone'), findsNothing);
  }

  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  Future<void> scrollTo(WidgetTester tester, double offset) async {
    scroll.jumpTo(offset);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'au premier défilement, la carte quitte l\'accueil et devient une '
      'pastille de la barre du haut', (tester) async {
    await open(tester);

    await scrollTo(tester, 200);

    expect(find.byType(RemotePlaybackNotice), findsNothing);
    expect(find.text('Sur iPhone'), findsOneWidget);
    expect(slot.docked, isTrue);
    await close(tester);
  });

  testWidgets('sans défilement, elle se range au bout de dockDelay',
      (tester) async {
    await open(tester);

    await tester
        .pump(RemotePlaybackBanner.dockDelay - const Duration(seconds: 1));
    expect(find.byType(RemotePlaybackNotice), findsOneWidget);
    expect(find.text('Sur iPhone'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(RemotePlaybackNotice), findsNothing);
    expect(find.text('Sur iPhone'), findsOneWidget);
    await close(tester);
  });

  testWidgets('revenir en haut de la page ne la ressort pas', (tester) async {
    await open(tester);
    await scrollTo(tester, 200);

    await scrollTo(tester, 0);

    expect(find.byType(RemotePlaybackNotice), findsNothing);
    expect(find.text('Sur iPhone'), findsOneWidget);
    await close(tester);
  });

  testWidgets('la pastille rouvre la carte sous elle, et un clic reprend',
      (tester) async {
    await open(tester);
    await scrollTo(tester, 200);

    await tester.tap(find.text('Sur iPhone'));
    await tester.pumpAndSettle();
    expect(find.byType(RemotePlaybackNotice), findsOneWidget);
    expect(find.text('Reprendre ici'), findsOneWidget);

    final polled = api.fetches;
    api.holdNext = true;
    await tester.tap(find.text('Phare Nord'));
    await tester.pumpAndSettle();
    // La reprise redemande la position : elle est partie.
    expect(api.fetches, polled + 1);
    await close(tester);
  });

  testWidgets('la croix de la carte rouverte écarte la lecture, sans reprendre',
      (tester) async {
    await open(tester);
    await scrollTo(tester, 200);
    await tester.tap(find.text('Sur iPhone'));
    await tester.pumpAndSettle();
    final polled = api.fetches;

    await tester.tap(find.byTooltip('Ignorer'));
    await tester.pumpAndSettle();

    expect(find.byType(RemotePlaybackNotice), findsNothing);
    expect(find.text('Sur iPhone'), findsNothing);
    expect(slot.play, isNull);
    expect(api.fetches, polled);
    await close(tester);
  });

  testWidgets('sans barre du haut, elle reste sur l\'accueil', (tester) async {
    await open(tester, withBar: false);

    await scrollTo(tester, 200);
    await tester.pump(RemotePlaybackBanner.dockDelay);
    await tester.pumpAndSettle();

    expect(find.byType(RemotePlaybackNotice), findsOneWidget);
    await close(tester);
  });
}
