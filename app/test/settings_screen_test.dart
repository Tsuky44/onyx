import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:onyx/models/models.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/settings/settings_categories.dart';
import 'package:onyx/screens/settings/settings_screen.dart';
import 'package:onyx/services/download_manager.dart';
import 'package:onyx/services/download_preferences.dart';
import 'package:onyx/services/network_status.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/utils/store_build.dart';

class _FakeApi extends ApiClient {
  int statsCalls = 0;

  @override
  String get baseUrl => 'http://maison.local';

  @override
  Future<User> getMe() async => throw Exception('hors ligne');

  @override
  Future<PlaybackStats> getMyPlaybackStats(
          {int days = 30, bool allTime = false}) async =>
      _stats(topUsers: const []);

  @override
  Future<PlaybackStats> getPlaybackStats({int days = 30, int? userId}) async {
    statsCalls++;
    return _stats(topUsers: [
      {'key': '1', 'label': 'mathis', 'plays': 3, 'watched_seconds': 7200},
    ]);
  }

  @override
  Future<List<User>> getUsers() async => [User(id: 1, username: 'mathis')];

  /// Le premier est celui-ci ; les suivants, les autres appareils du compte.
  int deviceCount = 1;

  @override
  Future<List<ConnectedDevice>> getMyDevices() async => [
        for (var i = 1; i <= deviceCount; i++)
          ConnectedDevice.fromJson({
            'id': i,
            'user_id': 1,
            'username': 'mathis',
            'device_name': i == 1 ? 'Salon' : 'Appareil $i',
            'client': 'Android TV 1.4.2',
            'last_seen_at': DateTime.now().toUtc().toIso8601String(),
            'is_current': i == 1,
          }),
      ];

  PlaybackStats _stats({required List<Map<String, Object>> topUsers}) =>
      PlaybackStats.fromJson({
        'days': 30,
        'totals': {
          'plays': 3,
          'watched_seconds': 7200,
          'active_users': 1,
          'movies': 0,
          'episodes': 3,
        },
        'daily': [
          for (var i = 0; i < 30; i++)
            {
              'date': '2026-09-${(i + 1).toString().padLeft(2, '0')}',
              'plays': i % 3,
              'watched_seconds': i * 60
            },
        ],
        'hour_of_day': List.filled(24, 0),
        'top_users': topUsers,
        'top_media': [
          {
            'key': 'show:Severance',
            'label': 'Severance',
            'secondary': '3 épisode(s)',
            'media_type': 'show',
            'plays': 3,
            'watched_seconds': 7200,
          },
        ],
        'clients': [
          {
            'key': 'Android TV',
            'label': 'Android TV',
            'plays': 3,
            'watched_seconds': 7200
          },
        ],
        'play_methods': [
          {
            'key': 'direct',
            'label': 'direct',
            'plays': 2,
            'watched_seconds': 5000
          },
          {
            'key': 'transcode',
            'label': 'transcode',
            'plays': 1,
            'watched_seconds': 2200
          },
        ],
      });
}

class _FakeAuth extends AuthProvider {
  _FakeAuth(super.api, this._permissions);

  final Permissions _permissions;

  @override
  User? get currentUser =>
      User(id: 1, username: 'mathis', permissions: _permissions);

  @override
  Permissions get permissions => _permissions;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<_FakeApi> pump(WidgetTester tester,
      {required double width,
      required Permissions permissions,
      String? initialSection,
      int devices = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _FakeApi()..deviceCount = devices;
    await api.initialize();
    final auth = _FakeAuth(api, permissions);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        // « Cet appareil » porte les téléchargements (ADR
        // 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur).
        ChangeNotifierProvider<DownloadManager>.value(
            value: DownloadManager.instance),
        ChangeNotifierProvider<DownloadPreferences>.value(
            value: DownloadPreferences.instance),
        ChangeNotifierProvider<NetworkStatus>(create: (_) => NetworkStatus()),
      ],
      child: MaterialApp(home: SettingsScreen(initialSection: initialSection)),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('un membre ne voit que son espace, avec ses appareils',
      (tester) async {
    await pump(tester, width: 1100, permissions: const Permissions());

    expect(find.text('Mon espace'), findsOneWidget);
    expect(find.text('Administration'), findsNothing);
    expect(find.text('Tableau de bord'), findsNothing);
    // La page ouverte d'emblée est le compte : ses appareils, sans les
    // statistiques, qui ont leur entrée à elles.
    expect(find.text('Salon'), findsOneWidget);
    expect(find.text('Cet appareil'), findsWidgets);
    expect(find.text('Temps regardé'), findsNothing);
    expect(find.text('Mes stats'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Les statistiques d'un compte ne demandent aucun droit (ADR
  // 2026-11-26-tsuky-statistiques-personnelles).
  testWidgets('un membre ouvre ses statistiques depuis leur entrée',
      (tester) async {
    final api =
        await pump(tester, width: 1100, permissions: const Permissions());

    await tester.tap(find.text('Mes stats'));
    await tester.pumpAndSettle();

    expect(find.text('Temps regardé'), findsOneWidget);
    expect(find.text('Mes titres les plus regardés'), findsOneWidget);
    expect(api.statsCalls, 0, reason: 'jamais les statistiques du serveur');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'un administrateur ouvre les statistiques dans un onglet d’Activité',
      (tester) async {
    final api = await pump(tester, width: 1100, permissions: Permissions.all);

    expect(find.text('Administration'), findsOneWidget);
    await tester.ensureVisible(find.text('Activité'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activité'));
    // La vue d'ensemble se rafraîchit seule : elle ne « se pose » jamais.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Vue d’ensemble'), findsOneWidget);
    // La vue d'ensemble lit la semaine ; la page Statistiques, elle, n'a encore
    // rien demandé.
    expect(api.statsCalls, 1);
    await tester.tap(find.text('Statistiques').first);
    await tester.pumpAndSettle();

    expect(api.statsCalls, 2);
    expect(find.text('Titres les plus regardés'), findsOneWidget);
    expect(find.text('Severance'), findsOneWidget);
    expect(find.text('Transcodage'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Recevoir un lien ne demande aucun droit : un membre l'ouvre depuis les
  // réglages, sans que la page lui liste des liens qu'il ne peut pas créer
  // (ADR-0037 §11).
  testWidgets('un membre sans droit de partage peut ouvrir un lien reçu',
      (tester) async {
    await pump(tester, width: 1100, permissions: const Permissions());

    final received = find.text('Ouvrir un lien reçu', skipOffstage: false);
    await tester.ensureVisible(received);
    await tester.pumpAndSettle();
    await tester.tap(received);
    await tester.pumpAndSettle();
    expect(find.text('Actifs'), findsNothing);
    expect(find.byTooltip('Actualiser'), findsNothing);

    await tester.ensureVisible(find.text('Ouvrir un lien de partage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ouvrir un lien de partage'));
    await tester.pumpAndSettle();
    expect(
        find.text('Collez le lien qu’on vous a envoyé. Il se regarde ici, '
            'sans compte.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Un magasin interdit à une app de proposer ses propres installeurs
  // (ADR-0046).
  testWidgets('un build store ne propose pas d’installer Onyx ailleurs',
      (tester) async {
    const install = 'Installer Onyx sur un autre appareil';
    await pump(tester,
        width: 1100,
        permissions: const Permissions(),
        initialSection: SettingsSections.account);
    expect(find.text(install), findsOneWidget);

    StoreBuild.overrideForTest(true);
    addTearDown(() => StoreBuild.overrideForTest(null));
    // Le drapeau est fixé au démarrage : la ligne constante n'est pas
    // reconstruite à chaud, on repart d'un arbre vide.
    await tester.pumpWidget(const SizedBox());
    await pump(tester,
        width: 1100,
        permissions: const Permissions(),
        initialSection: SettingsSections.account);
    expect(find.text(install), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // Dix-huit entrées faisaient chercher un réglage dans trois catégories :
  // les pages voisines partagent une entrée, empilées ou en onglets. « Mes
  // stats » en ajoute une à tout le monde (ADR
  // 2026-11-26-tsuky-statistiques-personnelles, qui relève le plafond de
  // l'ADR-0071).
  test('la navigation d’un administrateur tient en dix entrées', () {
    final categories = settingsCategoriesFor(Permissions.all);
    expect(categories.length, lessThanOrEqualTo(10));
    expect(categories.where((c) => !c.admin).length, lessThanOrEqualTo(6));
  });

  // L'adresse d'une page survit au regroupement : « l'historique » ouvre la
  // catégorie Activité sur son onglet, pas sur la vue d'ensemble.
  testWidgets('ouvrir une page regroupée ouvre sa catégorie à son onglet',
      (tester) async {
    final api = await pump(tester,
        width: 1100,
        permissions: Permissions.all,
        initialSection: SettingsSections.stats);

    expect(api.statsCalls, 1);
    expect(find.text('Titres les plus regardés'), findsOneWidget);
    expect(find.text('Vue d’ensemble'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Les téléchargements ne concernent que cet appareil (ADR-0100) : leur page
  // a rejoint « Cet appareil », et son ancienne adresse y mène (ADR
  // 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur).
  testWidgets('l’adresse des téléchargements ouvre Cet appareil',
      (tester) async {
    await pump(tester,
        width: 1400,
        permissions: const Permissions(),
        initialSection: SettingsSections.downloads);

    expect(find.text('Cet appareil'), findsWidgets);
    expect(find.text('TÉLÉCHARGEMENTS ET STOCKAGE', skipOffstage: false),
        findsOneWidget);
    expect(find.text('Épisodes suivants', skipOffstage: false), findsOneWidget);
    expect(find.text('Téléchargements et stockage'), findsNothing,
        reason: 'plus d’entrée à part dans la navigation');
    expect(tester.takeException(), isNull);
  });

  // Mon compte tient sur une page de cartes : plus d'onglets Profil, Synchro
  // Emby et Liens de partage, dont les cartes ouvrent la page entière (ADR
  // 2026-12-02-tsuky-mon-compte-et-son-profil).
  testWidgets('Mon compte est une seule page, sans onglets', (tester) async {
    await pump(tester,
        width: 1100,
        permissions: const Permissions(shareMedia: true),
        initialSection: SettingsSections.account);

    expect(find.text('Profil'), findsNothing);
    expect(find.text('Synchro Emby', skipOffstage: false), findsOneWidget,
        reason: 'la carte, pas l’onglet');
    expect(
        find.text('Mes liens de partage', skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Une liste d'appareils peut s'allonger : quatre d'abord, celui-ci en tête.
  testWidgets('les appareils connectés s’arrêtent à quatre, puis se déroulent',
      (tester) async {
    await pump(tester,
        width: 1100,
        permissions: const Permissions(),
        initialSection: SettingsSections.account,
        devices: 6);

    expect(find.text('Salon', skipOffstage: false), findsOneWidget);
    expect(find.text('Appareil 4', skipOffstage: false), findsOneWidget);
    expect(find.text('Appareil 5', skipOffstage: false), findsNothing);

    final more = find.text('Afficher plus (2)', skipOffstage: false);
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();

    expect(find.text('Appareil 6', skipOffstage: false), findsOneWidget);
    expect(find.text('Afficher moins', skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Chaque réglage vit sous la question « ça concerne qui ? » (ADR-0100) :
  // le compte, cet appareil, ou le serveur. Ce test refuse qu'un réglage du
  // serveur retourne dans une page d'utilisateur ou de bibliothèque.
  test('les réglages du serveur sont réunis dans l’entrée Serveur', () {
    final categories = settingsCategoriesFor(Permissions.all);
    final server =
        categories.firstWhere((c) => c.id == SettingsSections.server);

    for (final id in [
      SettingsSections.integrations,
      SettingsSections.security,
      SettingsSections.serverLogs,
      SettingsSections.announcement,
      SettingsSections.linkedServers,
    ]) {
      expect(server.opens(id), isTrue, reason: id);
      expect(categories.where((c) => c.opens(id)).map((c) => c.id), [server.id],
          reason: '$id ne doit se trouver que dans l’entrée Serveur');
    }
    expect(server.admin, isTrue);
  });

  test('un membre n’a ni l’entrée Serveur ni les réglages du serveur', () {
    final categories = settingsCategoriesFor(const Permissions());
    expect(categories.any((c) => c.id == SettingsSections.server), isFalse);
    expect(categories.every((c) => !c.admin), isTrue);
  });

  test('Mon compte n’a qu’une page, et les serveurs une seule entrée', () {
    final categories = settingsCategoriesFor(const Permissions());
    final account =
        categories.firstWhere((c) => c.id == SettingsSections.account);
    expect(account.sections, hasLength(1));
    expect(
        categories.where((c) => c.opens(SettingsSections.servers)).length, 1);
  });

  // Exigé par les magasins de toute app où l'on peut créer un compte.
  testWidgets('chacun peut supprimer son compte depuis Mon compte',
      (tester) async {
    await pump(tester, width: 1100, permissions: const Permissions());

    await tester.ensureVisible(find.text('Supprimer mon compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer mon compte'));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer votre compte ?'), findsOneWidget);
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmez avec votre mot de passe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sur téléphone, les catégories sont une liste qui ouvre une page',
      (tester) async {
    await pump(tester, width: 380, permissions: Permissions.all);

    expect(find.byType(AppBar), findsOneWidget);
    await tester.tap(find.text('Mon compte'));
    await tester.pumpAndSettle();

    expect(find.text('Salon'), findsOneWidget);
    expect(find.text('Mes appareils connectés'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
