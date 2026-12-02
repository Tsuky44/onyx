import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:onyx/models/models.dart';
import 'package:onyx/models/server_account.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/auth/user_choice_screen.dart';
import 'package:onyx/services/api_client.dart';

/// Le nom et le code d'un profil (ADR 2026-12-02-tsuky-mon-compte-et-son-
/// profil) : un profil à code ne s'ouvre qu'avec lui, et un compte renommé
/// reste le même compte sur l'appareil.

class _FakeApiClient extends ApiClient {
  final List<String> pinsTried = [];

  @override
  Future<User> getMe() async {
    final active = servers.active!;
    return User(id: active.userId ?? 1, username: active.username);
  }

  @override
  Future<bool> verifyProfilePin(ServerAccount account, String pin) async {
    pinsTried.add(pin);
    return pin == '4821';
  }

  @override
  Future<void> refreshAccountLinks() async {}
}

Future<void> _settle(AuthProvider auth) async {
  for (var i = 0; i < 200 && auth.isInitializing; i++) {
    await Future<void>.delayed(Duration.zero);
  }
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

  /// La télévision du salon : Mathis, dont le profil a un code, et Léa.
  Future<_FakeApiClient> sharedTelevision() async {
    final api = _FakeApiClient();
    await api.initialize();
    await api.rememberSession(
      serverUrl: 'http://maison.local',
      username: 'mathis',
      token: 'jeton-mathis',
      userId: 1,
    );
    await api.rememberSession(
      serverUrl: 'http://maison.local',
      username: 'lea',
      token: 'jeton-lea',
      userId: 2,
    );
    await api.servers
        .rememberProfile(api.servers.accounts.first.id, profileLocked: true);
    return api;
  }

  test('le profil sait son code et la date du compte, d’un serveur qui les dit',
      () {
    final user = User.fromJson({
      'id': 1,
      'username': 'mathis',
      'created_at': '2025-03-14T00:00:00Z',
      'profile_locked': true,
    });
    expect(user.profileLocked, isTrue);
    expect(user.canEditProfile, isTrue);
    expect(user.createdAt?.toUtc(), DateTime.utc(2025, 3, 14));

    final old = User.fromJson({'id': 1, 'username': 'mathis'});
    expect(old.canEditProfile, isFalse,
        reason: 'un serveur ancien ne sait ni renommer ni poser de code');
    expect(User.fromJson(user.toJson()).canEditProfile, isTrue,
        reason: 'le profil en cache garde ce que le serveur sait faire');
  });

  test('un profil à code n’est pas ouvert d’office comme personne par défaut',
      () async {
    final api = await sharedTelevision();
    await api.servers.setDefaultUser(api.servers.accounts.first.id, value: true);

    final auth = AuthProvider(api, startupRetryPauses: const []);
    await _settle(auth);

    expect(auth.needsUserChoice, isTrue,
        reason: 'l’étoile ne doit pas suffire à passer le code');
    expect(auth.isAuthenticated, isFalse);
  });

  test('un compte renommé garde son identifiant, au login suivant aussi',
      () async {
    final api = await sharedTelevision();
    final mathis = api.servers.accounts.first;

    await api.servers.rememberProfile(mathis.id, username: 'Mathieu');
    expect(api.servers.accountById(mathis.id)?.username, 'Mathieu');

    await api.rememberSession(
      serverUrl: 'http://maison.local',
      username: 'Mathieu',
      token: 'jeton-neuf',
      userId: 1,
    );
    expect(api.servers.accounts, hasLength(2),
        reason: 'se reconnecter sous le nouveau nom ne fait pas un doublon');
    expect(api.servers.accountById(mathis.id)?.username, 'Mathieu');
    expect(api.servers.accountById(mathis.id)?.profileLocked, isTrue);
  });

  testWidgets('« Qui regarde ? » demande le code d’un profil verrouillé',
      (tester) async {
    // Le pavé entier à l'écran : sur la surface de test par défaut, la
    // fenêtre défile et cache sa dernière rangée.
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = await tester.runAsync(sharedTelevision);
    final auth = AuthProvider(api!, startupRetryPauses: const []);
    await tester.runAsync(() => _settle(auth));

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: Provider<ApiClient>.value(
          value: api,
          child: const MaterialApp(home: UserChoiceScreen(atStartup: true)),
        ),
      ),
    );

    await tester.tap(
        find.bySemanticsLabel('Regarder en tant que mathis, avec son code'));
    await tester.pumpAndSettle();
    expect(find.text('Code de mathis'), findsOneWidget);

    Future<void> type(String pin) async {
      for (final digit in pin.split('')) {
        await tester.tap(find.text(digit));
        await tester.pump();
      }
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }

    await type('0000');
    expect(find.text('Code incorrect.'), findsOneWidget);
    expect(auth.isAuthenticated, isFalse);

    await type('4821');
    await tester.runAsync(() async {
      for (var i = 0; i < 50 && !auth.isAuthenticated; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    });

    expect(api.pinsTried, ['0000', '4821']);
    expect(auth.currentUser?.username, 'mathis');
  });
}
