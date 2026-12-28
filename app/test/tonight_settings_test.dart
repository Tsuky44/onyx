import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/tonight_answer.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/tonight_provider.dart';
import 'package:onyx/screens/settings/user_admin_sections.dart';
import 'package:onyx/screens/settings/widgets/tonight_settings.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Couper les idées pour ce soir : chez soi, et pour un autre compte (ADR
/// 2026-12-28-fytroz-couper-les-idees-du-soir).

User _user(int id, String name, {TonightOff? off, bool admin = false}) => User(
      id: id,
      username: name,
      permissions: admin ? Permissions.all : const Permissions(),
      tonightOff: off,
      supportsTonightChoice: true,
    );

class _Api extends ApiClient {
  _Api({this.answer = const TonightAnswer(canTurnOff: true), this.lea});

  TonightAnswer answer;
  User? lea;
  final List<bool> mine = [];
  final List<(int, bool)> others = [];

  @override
  Future<TonightAnswer> getTonight() async => answer;

  @override
  Future<TonightAnswer> setMyTonight(bool enabled) async {
    mine.add(enabled);
    return answer = TonightAnswer(
        off: enabled ? null : TonightOff.self, canTurnOff: true);
  }

  @override
  Future<List<User>> getUsers() async =>
      [_user(1, 'mathis', admin: true), lea!];

  @override
  Future<User> setUserTonight(int userId, bool enabled) async {
    others.add((userId, enabled));
    return lea = _user(3, 'lea', off: enabled ? null : TonightOff.admin);
  }
}

class _Auth extends AuthProvider {
  _Auth(super.api);

  final User _me = _user(1, 'mathis', admin: true);

  @override
  User? get currentUser => _me;

  @override
  Permissions get permissions => _me.permissions;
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

  Future<void> pump(WidgetTester tester, _Api api, Widget child) async {
    final tonight = TonightProvider(api);
    final auth = _Auth(api);
    addTearDown(tonight.dispose);
    addTearDown(auth.dispose);
    await tonight.load();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<TonightProvider>.value(value: tonight),
      ],
      child: MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('le compte coupe ses idées puis les remet', (tester) async {
    final api = _Api();
    await pump(tester, api, const AccountTonightCard());
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(api.mine, [false, true]);
  });

  testWidgets('ce qu’un administrateur a coupé ne se remet pas de chez soi',
      (tester) async {
    await pump(
      tester,
      _Api(
          answer: const TonightAnswer(off: TonightOff.admin, canTurnOff: true)),
      const AccountTonightCard(),
    );
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    expect(
        find.text('Un administrateur les a désactivées pour votre compte.'),
        findsOneWidget);
  });

  testWidgets('rien sur un serveur qui ne sait pas les couper', (tester) async {
    await pump(tester, _Api(answer: const TonightAnswer()),
        const AccountTonightCard());
    expect(find.byType(Switch), findsNothing);
  });

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('Actions pour lea'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('réactiver ce que la personne a coupé demande confirmation',
      (tester) async {
    final api = _Api(lea: _user(3, 'lea', off: TonightOff.self));
    await pump(tester, api, const UsersSection());
    expect(find.textContaining('désactivées par ce compte'), findsOneWidget);

    await choose(tester, 'Réactiver les idées pour ce soir');
    expect(find.textContaining('lea les a désactivées dans son compte'),
        findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(api.others, isEmpty);

    await choose(tester, 'Réactiver les idées pour ce soir');
    await tester.tap(find.text('Réactiver'));
    await tester.pumpAndSettle();
    expect(api.others, [(3, true)]);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('couper, ou remettre ce qu’on a coupé, ne demande rien',
      (tester) async {
    final api = _Api(lea: _user(3, 'lea'));
    await pump(tester, api, const UsersSection());
    await choose(tester, 'Désactiver les idées pour ce soir');
    await choose(tester, 'Réactiver les idées pour ce soir');
    expect(api.others, [(3, false), (3, true)]);
    await tester.pump(const Duration(seconds: 10));
  });
}
