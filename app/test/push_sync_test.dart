import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/l10n/app_language.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/push_offer.dart';
import 'package:onyx/models/request_feed.dart';
import 'package:onyx/models/server_account.dart';
import 'package:onyx/services/push/push_sync.dart';
import 'package:onyx/services/request_alerts/request_alert_watch.dart';
import 'package:onyx_push/onyx_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Le module natif, vu du Dart : ce qui est abonné, et pour quelle clé.
class _FakePush extends OnyxPush {
  _FakePush(this.subscribed);

  final Set<String> subscribed;
  final Map<String, String> keys = {};
  final Map<String, String?> patterns = {};
  final Map<String, String?> answersTo = {};
  Map<String, String> words = const {};
  Set<String>? kinds;
  bool googleAnswers = true;

  @override
  Future<Set<String>> accounts() async => {...subscribed};

  @override
  Future<void> setKinds(Set<String> kinds) async => this.kinds = kinds;

  final Set<String> signedOut = {};

  @override
  Future<void> signOut(String account) async => signedOut.add(account);

  @override
  Future<void> unsubscribe(String account) async => subscribed.remove(account);

  @override
  Future<PushAddress> subscribe({
    required String account,
    required String vapid,
    required Set<String> kinds,
    String? bodyPattern,
    String? server,
    Map<String, String> liveWords = const {},
  }) async {
    if (!googleAnswers) throw StateError('network');
    subscribed.add(account);
    keys[account] = vapid;
    patterns[account] = bodyPattern;
    answersTo[account] = server;
    words = liveWords;
    return PushAddress(url: 'https://push/$account', p256dh: 'p', auth: 'a');
  }
}

/// S'abonner à chaque serveur de l'appareil (ADR 2026-12-24).
void main() {
  const home = ServerAccount(id: 'home', url: 'http://maison', username: 'lea');
  const friend = ServerAccount(
      id: 'friend', url: 'http://paul', username: 'lea', label: 'Chez Paul');
  const both = {PushOffer.newRequest, PushOffer.requestUpdate};

  late List<ServerAccount> accounts;

  /// La clé de chaque serveur ; null : il n'envoie rien ; absent : muet.
  late Map<String, String?> servers;
  late Map<String, String> saved;
  late Set<String> onScreen;
  late List<String> deleted;

  PushSync sync(_FakePush push, {Set<String> signedOut = const {}, String? current}) => PushSync(
        signedOut: signedOut,
        current: current,
        accounts: () => accounts,
        offer: (account) async {
          if (!servers.containsKey(account.id)) throw StateError('muet');
          final key = servers[account.id];
          return key == null ? null : PushOffer(publicKey: key, kinds: both);
        },
        save: (account, address, _, follows, {required isCurrent}) async {
          saved[account.id] = address.url;
          if (isCurrent) onScreen.add(account.id);
        },
        delete: (account) async => deleted.add(account.id),
        bridge: push,
      );

  setUp(() {
    accounts = [home, friend];
    servers = {'home': 'cle-maison', 'friend': 'cle-paul'};
    saved = {};
    onScreen = {};
    deleted = [];
  });
  tearDown(AppLanguage.resetForTest);

  test('chaque compte s’abonne pour la clé de son serveur', () async {
    final push = _FakePush({});
    final result = await sync(push).run(both);

    expect(push.keys, {'home': 'cle-maison', 'friend': 'cle-paul'});
    expect(
        saved, {'home': 'https://push/home', 'friend': 'https://push/friend'});
    expect(push.patterns['friend'], '{0} — sur Chez Paul');
    // De quoi suivre une carte que le serveur lance, app fermée.
    expect(push.answersTo, {'home': 'http://maison', 'friend': 'http://paul'});
    expect(push.words['arrival'], 'Prêt vers');
    expect(result.complete, isTrue);
    expect(result.offered, both);
  });

  test('chaque serveur sait si son compte est celui que l’app montre',
      () async {
    await sync(_FakePush({}), current: 'friend').run(both);
    expect(saved.keys, {'home', 'friend'});
    expect(onScreen, {'friend'});
  });

  test('avec un seul serveur, la notification ne le nomme pas', () async {
    accounts = [home];
    final push = _FakePush({});
    await sync(push).run(both);
    expect(push.patterns['home'], isNull);
  });

  test('un compte retiré de l’appareil n’est plus abonné', () async {
    accounts = [home];
    final push = _FakePush({'home', 'friend'});
    await sync(push).run(both);
    expect(push.subscribed, {'home'});
  });

  // Ses clés sont tout ce qui permettra de lire « Nouveau mot de passe ».
  test('un compte déconnecté garde ses clés, sans rien recevoir d’autre',
      () async {
    accounts = [home];
    final push = _FakePush({'home', 'friend', 'ancien'});
    await sync(push, signedOut: {'friend'}).run(both);

    expect(push.signedOut, {'friend'});
    expect(push.subscribed, {'home', 'friend'});
    expect(push.keys.keys, ['home'], reason: 'il n’a plus de session');
  });

  test('un serveur sans notifications laisse la place au relevé', () async {
    servers['friend'] = null;
    final push = _FakePush({'friend'});
    final result = await sync(push).run(both);
    expect(push.subscribed, {'home'});
    expect(result.complete, isTrue);
  });

  test('un serveur muet garde son abonnement, et le passage est à refaire',
      () async {
    servers.remove('friend');
    final push = _FakePush({'friend'});
    final result = await sync(push).run(both);
    expect(push.subscribed, {'home', 'friend'});
    expect(result.complete, isFalse);
  });

  test('Google muet : rien n’est confié au serveur, et c’est à refaire',
      () async {
    final push = _FakePush({})..googleAnswers = false;
    final result = await sync(push).run(both);
    expect(saved, isEmpty);
    expect(result.complete, isFalse);
  });

  test('tout couper désabonne, et vaut aussi pour un serveur muet', () async {
    servers.remove('friend');
    final push = _FakePush({'home', 'friend'});
    await sync(push).run(const {});
    expect(deleted, ['home']);
    expect(push.subscribed, {'friend'});
    expect(push.kinds, isEmpty,
        reason: 'le serveur muet enverra encore : l’appareil se tait');
  });

  test('le relevé ne redit pas une demande déjà annoncée par un message',
      () async {
    SharedPreferences.setMockInitialValues(
        {'request_alerts_cursor_v1': '{"home":40}'});
    accounts = [home];
    RequestFeedEntry request(int id) => RequestFeedEntry(
          id: id,
          mediaType: RequestMediaType.movie,
          tmdbId: 603,
          title: 'Matrix',
          posterPath: null,
          seasons: const [],
          requester: 'paul',
          requestedAt: null,
        );
    final alerts = await RequestAlertWatch(
      accounts: () => accounts,
      fetch: (_, __) async =>
          RequestFeed(cursor: 42, requests: [request(41), request(42)]),
      alreadyAnnounced: (_) async => {41},
    ).check();
    expect(alerts.map((alert) => alert.entry.id), [42],
        reason: 'un message perdu se rattrape, un message reçu ne se répète '
            'pas');
  });

  test('l’identifiant d’une demande est celui que calcule le module natif', () {
    // La même valeur est vérifiée par NoticeTest.kt.
    final alert = NewRequestAlert(
      accountId: 'maison_1',
      entry: RequestFeedEntry(
        id: 42,
        mediaType: RequestMediaType.tv,
        tmdbId: 1399,
        title: '',
        posterPath: null,
        seasons: const [1],
        requester: '',
        requestedAt: null,
      ),
    );
    expect(alert.notificationId, 253435197);
  });
}
