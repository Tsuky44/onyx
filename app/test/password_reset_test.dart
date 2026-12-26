import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/otp.dart';
import 'package:onyx/models/password_reset.dart';
import 'package:onyx/models/server_account.dart';
import 'package:onyx/navigation/notice_opener.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/auth/new_password_screen.dart';
import 'package:onyx/screens/settings/widgets/admin/password_reset_dialog.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/server_registry.dart';
import 'package:onyx/services/signed_out_accounts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reprendre un compte dont on a oublié le mot de passe (ADR
/// 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe).

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _home = 'http://maison.local';

class _Api extends ApiClient {
  bool dead = false;
  bool asksCode = false;
  final opened = <Set<String>>[];
  final set = <(String, String, String)>[];
  final signIns = <(String, String)>[];
  List<ResetPhone> phones = const [];

  @override
  Future<String> checkPasswordReset(PasswordResetLink link) async {
    if (dead) {
      final request = RequestOptions(path: '/');
      throw DioException(
        requestOptions: request,
        response: Response(
            requestOptions: request,
            statusCode: 410,
            data: {'error': 'Ce lien a expiré.'}),
      );
    }
    return 'lea';
  }

  @override
  Future<void> completePasswordReset(
          PasswordResetLink link, String newPassword) async =>
      set.add((link.serverUrl, link.token, newPassword));

  @override
  Future<User> signInAt({
    required String serverUrl,
    required String username,
    required String password,
    bool activate = false,
  }) async {
    if (asksCode) {
      throw OtpRequired(OtpChallenge(
          serverUrl: serverUrl, challenge: 'abc', setup: false));
    }
    signIns.add((username, password));
    await rememberSession(
      serverUrl: serverUrl,
      username: username,
      token: 'neuf',
      userId: 7,
      activate: activate,
    );
    return User(id: 7, username: username);
  }

  @override
  Future<User> getMe() async => User(id: 7, username: 'lea');

  @override
  Future<List<ResetPhone>> getPasswordResetPhones(int userId) async => phones;

  @override
  Future<PasswordResetTicket> createPasswordReset(
      int userId, Set<String> phones) async {
    opened.add(phones);
    return PasswordResetTicket(token: _token, sent: phones.length);
  }

  @override
  String get baseUrl => _home;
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

  group('le lien', () {
    test('se relit tel que l’administrateur l’envoie, message autour compris',
        () {
      const sent = PasswordResetLink(serverUrl: _home, token: _token);
      final read = PasswordResetLink.tryParse('Voilà : ${sent.url}\nBises')!;
      expect((read.serverUrl, read.token), (_home, _token));
    });

    test('garde le préfixe d’un serveur derrière un proxy', () {
      final link =
          PasswordResetLink.tryParse('https://nas.fr/onyx/?reset=$_token')!;
      expect(link.serverUrl, 'https://nas.fr/onyx');
    });

    test('le code seul vaut pour l’adresse déjà saisie', () {
      final link =
          PasswordResetLink.tryParse(' $_token ', fallbackServer: 'maison.local')!;
      expect((link.serverUrl, link.token), (_home, _token));
      expect(PasswordResetLink.tryParse(_token), isNull);
    });

    test('une invitation ou n’importe quel texte n’en est pas un', () {
      for (final raw in ['', 'bonjour', '$_home/?invite=$_token', _home]) {
        expect(PasswordResetLink.tryParse(raw, fallbackServer: _home), isNull,
            reason: raw);
      }
    });
  });

  group('un compte quitté', () {
    const lea = ServerAccount(id: 'lea', url: _home, username: 'lea');

    test('reste connu 90 jours, sans jeton', () async {
      final then = DateTime(2026, 9, 1);
      await SignedOutAccounts.remember(lea, now: then);
      Future<int> after(int days) async =>
          (await SignedOutAccounts.load(now: then.add(Duration(days: days))))
              .length;
      expect(await after(89), 1);
      expect(await after(90), 0);
    });

    test('l’est par la déconnexion, et ne l’est plus au retour', () async {
      final registry = ServerRegistry();
      await registry.load();
      Future<ServerAccount> signIn() => registry.remember(
          url: _home, username: 'lea', token: 'secret', userId: 7);
      final account = await signIn();

      await registry.forget(account.id);
      expect((await SignedOutAccounts.find(account.id))?.url, _home);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('onyx_signed_out_v1'), isNot(contains('secret')));

      await signIn();
      expect(await SignedOutAccounts.find(account.id), isNull);
    });

    test('changer d’adresse n’est pas se déconnecter', () async {
      final registry = ServerRegistry();
      await registry.load();
      final account =
          await registry.remember(url: _home, username: 'lea', token: 't');
      await registry.updateUrl(account.id, 'http://10.0.0.2');
      expect(await SignedOutAccounts.load(), isEmpty);
    });

    // Le serveur et l'app oublient ensemble : un écart ferait proposer un
    // téléphone qui n'ouvre plus rien.
    test('est oublié en même temps par le serveur', () {
      expect(File('../server/push/signed_out.go').readAsStringSync(),
          contains('SignedOutLife = 90 * 24 * time.Hour'));
      expect(SignedOutAccounts.life, const Duration(days: 90));
    });
  });

  Future<(_Api, AuthProvider, GlobalKey<NavigatorState>)> app(
      WidgetTester tester) async {
    final api = _Api();
    await api.initialize();
    final auth = AuthProvider(api);
    addTearDown(auth.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(body: Text('Connexion')),
      ),
    ));
    await tester.pumpAndSettle();
    return (api, auth, navigator);
  }

  testWidgets(
      'toucher la notification, déconnecté : on choisit son mot de passe et '
      'on est connecté', (tester) async {
    final (api, auth, navigator) = await app(tester);
    final account = await api.rememberSession(
        serverUrl: _home, username: 'lea', token: 'vieux', userId: 7);
    await api.clearAuth();
    expect(auth.isAuthenticated, isFalse);

    final opener = NoticeOpener(auth: auth, navigatorKey: navigator);
    addTearDown(opener.dispose);
    opener.open(NoticeTarget(
        route: 'password_reset:$_token', accountId: account.id));
    await tester.pumpAndSettle();
    expect(find.textContaining('lea'), findsOneWidget);
    expect(find.textContaining('maison.local'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'court');
    await tester.tap(find.text('Enregistrer et me connecter'));
    await tester.pumpAndSettle();
    expect(api.set, isEmpty, reason: 'huit caractères au moins');

    await tester.enterText(find.byType(TextField), 'un-bon-mot-de-passe');
    await tester.tap(find.text('Enregistrer et me connecter'));
    await tester.pumpAndSettle();

    expect(api.set, [(_home, _token, 'un-bon-mot-de-passe')]);
    expect(api.signIns, [('lea', 'un-bon-mot-de-passe')]);
    expect(auth.isAuthenticated, isTrue);
    expect(find.byType(NewPasswordScreen), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  // Le message du serveur : si l'un des deux change de nom, l'app ouvrirait
  // l'accueil sans un mot.
  test('la route est celle qu’écrit le serveur', () {
    expect(File('../server/handlers/password_reset.go').readAsStringSync(),
        contains('routePasswordReset = "password_reset"'));
  });

  testWidgets('un compte inconnu de l’appareil n’ouvre rien', (tester) async {
    final (_, auth, navigator) = await app(tester);
    final opener = NoticeOpener(auth: auth, navigatorKey: navigator);
    addTearDown(opener.dispose);
    opener.open(const NoticeTarget(
        route: 'password_reset:$_token', accountId: 'disparu'));
    await tester.pumpAndSettle();
    expect(find.byType(NewPasswordScreen), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('un lien mort le dit et ne propose que de fermer',
      (tester) async {
    final (api, _, navigator) = await app(tester);
    api.dead = true;
    navigator.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const NewPasswordScreen(
            link: PasswordResetLink(serverUrl: _home, token: _token))));
    await tester.pumpAndSettle();
    expect(find.text('Ce lien a expiré.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    expect(find.text('Connexion'), findsOneWidget);
  });

  testWidgets('un compte à deux étapes demande encore son code',
      (tester) async {
    final (api, auth, navigator) = await app(tester);
    api.asksCode = true;
    navigator.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const NewPasswordScreen(
            link: PasswordResetLink(serverUrl: _home, token: _token))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'un-bon-mot-de-passe');
    await tester.tap(find.text('Enregistrer et me connecter'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Valider'), findsOneWidget);
    expect(auth.isAuthenticated, isFalse);
  });

  group('la fiche de l’administrateur', () {
    final lea = User(id: 7, username: 'lea');

    Future<PasswordResetChoice?> Function() dialog(
        WidgetTester tester, _Api api) {
      PasswordResetChoice? choice;
      return () async {
        await tester.pumpWidget(MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => choice = await showPasswordResetDialog(
                  context,
                  api: api,
                  user: lea),
              child: const Text('go'),
            ),
          ),
        ));
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();
        return choice;
      };
    }

    testWidgets('dit qui sera prévenu, et n’envoie qu’aux appareils cochés',
        (tester) async {
      final api = _Api()
        ..phones = [
          const ResetPhone(id: 'a', name: 'iPhone de Léa'),
          ResetPhone(
              id: 'b',
              name: 'Tablette du salon',
              signedOutAt: DateTime(2026, 12, 3)),
        ];
      await dialog(tester, api)();
      expect(find.text('Connecté'), findsOneWidget);
      expect(find.textContaining('Déconnecté le'), findsOneWidget);

      await tester.tap(find.text('Tablette du salon'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Envoyer'));
      await tester.pumpAndSettle();

      expect(api.opened, [
        {'a'}
      ]);
      expect(find.text('Notification envoyée'), findsOneWidget);
      expect(find.text('$_home/?reset=$_token'), findsOneWidget);
    });

    testWidgets('sans téléphone, il reste le lien', (tester) async {
      final api = _Api();
      await dialog(tester, api)();
      await tester.tap(find.text('Créer un lien'));
      await tester.pumpAndSettle();
      expect(api.opened, [<String>{}]);
      expect(find.text('Lien créé'), findsOneWidget);
    });
  });

  test('le serveur relit l’abonnement que l’app envoie', () {
    final body = File('../server/handlers/push.go').readAsStringSync();
    expect(body, contains('`json:"password_reset"`'));
    expect(jsonEncode({'password_reset': true}), contains('password_reset'));
  });
}
