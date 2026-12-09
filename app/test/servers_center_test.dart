import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:onyx/models/models.dart';
import 'package:onyx/models/server_account.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/settings/add_server_screen.dart';
import 'package:onyx/screens/settings/servers/server_detail.dart';
import 'package:onyx/screens/settings/servers/servers_center.dart';
import 'package:onyx/screens/settings/servers/servers_center_screen.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/server_status_board.dart';

import 'support/notice_bench.dart';

/// Le centre des serveurs : la liste des serveurs de l'appareil et la fiche
/// de chacun, qui remplacent la grille « Quel serveur ? » et la liste des
/// paramètres.

class _FakeApiClient extends ApiClient {
  final Map<String, User> profiles = {};
  List<SuggestedPeerServer> suggested = const [];

  @override
  Future<User> getMe() async {
    final user = profiles[baseUrl];
    if (user == null) throw Exception('aucun profil pour $baseUrl');
    return user;
  }

  @override
  Future<void> refreshAccountLinks() async {}

  @override
  Future<List<SuggestedPeerServer>> getSuggestedPeerServers() async =>
      suggested;
}

/// Sans réseau : la maison répond en 12 ms, Paul ne répond pas.
ServerStatusBoard _board() => ServerStatusBoard(
      probe: (url) async => url == 'http://maison.local'
          ? ServerStatus(
              online: true,
              checkedAt: DateTime(2026),
              latency: const Duration(milliseconds: 12),
              version: '1.14.2',
            )
          : ServerStatus(online: false, checkedAt: DateTime(2026)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final appBoard = ServerStatusBoard.shared;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    ServerStatusBoard.shared = _board();
    NoticeBench.reset();
  });
  tearDown(() => ServerStatusBoard.shared = appBoard);

  /// Deux serveurs : la maison (active, où mathis et un enfant à code ont un
  /// compte) et Paul.
  Future<AuthProvider> buildAuth(
    WidgetTester tester, {
    List<SuggestedPeerServer> suggested = const [],
  }) async {
    final api = _FakeApiClient()..suggested = suggested;
    await tester.runAsync(() async {
      await api.initialize();
      api.profiles['http://maison.local'] = User(id: 1, username: 'mathis');
      api.profiles['http://paul.local'] = User(id: 7, username: 'lea');
      await api.rememberSession(
          serverUrl: 'http://paul.local', username: 'lea', token: 'b');
      final child = await api.rememberSession(
          serverUrl: 'http://maison.local', username: 'enfant', token: 'c');
      await api.servers.rememberProfile(child.id, profileLocked: true);
      await api.rememberSession(
          serverUrl: 'http://maison.local', username: 'mathis', token: 'a');
    });
    final auth = AuthProvider(api, startupRetryPauses: const []);
    addTearDown(() => tester.runAsync(() async => auth.dispose()));
    await tester.runAsync(() async {
      for (var i = 0; i < 200 && auth.isInitializing; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    });
    return auth;
  }

  Future<void> pumpCenter(WidgetTester tester, AuthProvider auth,
      {Size size = const Size(1400, 1100)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: auth.apiClient),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: const MaterialApp(home: ServersCenterScreen()),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> settleSwitch(WidgetTester tester, AuthProvider auth) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 200 && auth.isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
  }

  // Une liste et une seule fiche laissaient l'écran à moitié vide : sur un
  // écran large, chaque serveur a sa fiche, côte à côte (ADR
  // 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur).
  testWidgets('sur un écran large, chaque serveur a sa fiche, côte à côte',
      (tester) async {
    final auth = await buildAuth(tester);
    await pumpCenter(tester, auth);

    Finder sheetOf(String url) =>
        find.byWidgetPredicate((w) => w is ServerDetail && w.server.url == url);
    expect(find.byType(ServerDetail), findsNWidgets(2));
    final maison = tester.getRect(sheetOf('http://maison.local'));
    final paul = tester.getRect(sheetOf('http://paul.local'));
    expect(paul.top, maison.top);
    expect(paul.left, greaterThan(maison.right));

    expect(find.text('En ligne · 12 ms'), findsOneWidget);
    expect(find.text('Hors ligne'), findsOneWidget,
        reason: 'on voit sans cliquer qu’un serveur ne répond pas');
    expect(find.text('Version 1.14.2'), findsOneWidget);
    // Le serveur où l'on est change de profil ; l'autre s'ouvre.
    expect(find.text('Vous êtes ici'), findsOneWidget);
    expect(find.text('Changer de profil'), findsOneWidget);
    expect(find.text('Aller sur ce serveur'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'aller sur un autre serveur depuis sa fiche, puis y revenir d’un geste',
      (tester) async {
    final auth = await buildAuth(tester);
    await pumpCenter(tester, auth);

    await tester.tap(find.text('paul.local').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aller sur ce serveur'));
    await settleSwitch(tester, auth);

    expect(auth.activeServer?.url, 'http://paul.local');
    // La bulle de Notices : un banc sans NoticeLayer la lit au service.
    expect(NoticeBench.message, 'Vous êtes sur paul.local.');
    expect(NoticeBench.shown?.actionLabel, 'Revenir');

    NoticeBench.shown!.onAction!();
    await settleSwitch(tester, auth);
    expect(auth.activeServer?.username, 'mathis');
  });

  testWidgets('un profil à code demande son code avant d’ouvrir',
      (tester) async {
    final auth = await buildAuth(tester);
    await pumpCenter(tester, auth);

    await tester.tap(find.text('enfant'));
    await tester.pumpAndSettle();

    expect(find.text('Code de enfant'), findsOneWidget);
    expect(auth.activeServer?.username, 'mathis',
        reason: 'rien ne bascule tant que le code n’est pas donné');
  });

  testWidgets('sur un écran étroit, la fiche s’ouvre en page', (tester) async {
    final auth = await buildAuth(tester);
    await pumpCenter(tester, auth, size: const Size(360, 900));

    expect(find.byType(ServerDetailPage), findsNothing);
    await tester.tap(find.text('paul.local'));
    await tester.pumpAndSettle();

    expect(find.byType(ServerDetailPage), findsOneWidget);
    expect(find.text('Aller sur ce serveur'), findsOneWidget);
  });

  testWidgets(
      'Ajouter propose les serveurs pairs mutuellement acceptés par les admins',
      (tester) async {
    final auth = await buildAuth(tester, suggested: const [
      SuggestedPeerServer(
        serverId: 'peer-2',
        name: 'Chez Jo',
        url: 'https://jo.local',
      ),
    ]);
    await pumpCenter(tester, auth);

    await tester.ensureVisible(find.text('Ajouter un serveur'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajouter un serveur'));
    await tester.pumpAndSettle();

    expect(find.byType(AddServerScreen), findsOneWidget);
    expect(find.text('Serveurs proposés'), findsOneWidget);
    expect(find.text('Chez Jo'), findsOneWidget);
  });
}
