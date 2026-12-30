import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/device_pairing.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/link_relay/link_box.dart';
import 'package:onyx/services/link_relay/link_socket.dart';
import 'package:onyx/services/link_relay/link_wait.dart';
import 'package:onyx/services/link_relay/relayed_tv_link.dart';
import 'package:onyx/services/link_relay/tv_link_courier.dart';
import 'package:onyx/services/tv_link.dart';
import 'package:onyx/services/tv_offer.dart';
import 'package:onyx/tv/launcher_link.dart';

const _letter = {
  'server': 'https://onyx.example',
  'token': 'jeton',
  'user': {'id': 7, 'username': 'mathis'},
};

class _Socket implements LinkSocket {
  final StreamController<Uint8List> incoming = StreamController<Uint8List>();
  final List<String> sent = [];
  bool closed = false;

  @override
  Stream<Uint8List> get letters => incoming.stream;

  @override
  void send(String text) => sent.add(text);

  @override
  Future<void> close() async {
    closed = true;
    if (!incoming.isClosed) unawaited(incoming.close());
  }
}

class _LocalLink implements TvLinkSession {
  _LocalLink({this.offer = _offer});

  static const _offer = TvLinkOffer(
    url: 'http://192.168.1.42:41234/link?c=abc&n=Salon',
    host: '192.168.1.42',
    port: 41234,
  );

  final TvLinkOffer? offer;
  final Completer<TvLinkPayload> completer = Completer<TvLinkPayload>();
  bool stopped = false;

  @override
  Future<TvLinkOffer?> start({required String deviceName}) async => offer;

  @override
  Future<TvLinkPayload> get linked => completer.future;

  @override
  Future<void> stop() async => stopped = true;
}

/// Répond selon un script, et retient ce qu'on lui a demandé.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);

  final Object Function(RequestOptions) answer;
  final List<(RequestOptions, Uint8List)> asked = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final body = BytesBuilder();
    if (requestStream != null) await requestStream.forEach(body.add);
    asked.add((options, body.toBytes()));
    final result = answer(options);
    if (result is DioExceptionType) {
      throw DioException(requestOptions: options, type: result);
    }
    final (status, json) = result as (int, Object);
    return ResponseBody.fromString(jsonEncode(json), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _Api extends ApiClient {
  int minted = 0;

  @override
  String get baseUrl => 'http://192.168.1.50:8080';

  @override
  Future<DeviceSession> createDeviceSession() async {
    minted++;
    return DeviceSession(
        token: 'session-$minted',
        user: User.fromJson({'id': 7, 'username': 'm'}));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('la boîte', () {
    test('ce que le téléphone ferme, seul l’écran qui a la clé l’ouvre', () {
      final screen = HostedLinkBox.create();
      final phone = LinkBox.parse(screen.box.param)!;
      expect(phone.id, screen.box.id);

      final sealed = phone.seal(_letter);
      expect(screen.box.open(sealed), _letter);
      expect(String.fromCharCodes(sealed), isNot(contains('jeton')));
      expect(HostedLinkBox.create().box.open(sealed), isNull);
    });

    test('un message abîmé ou coupé ne s’ouvre pas', () {
      final box = HostedLinkBox.create().box;
      final sealed = box.seal(_letter);
      for (final index in [0, 20, sealed.length - 1]) {
        final broken = Uint8List.fromList(sealed)..[index] ^= 1;
        expect(box.open(broken), isNull, reason: 'octet $index');
      }
      expect(box.open(Uint8List(0)), isNull);
      expect(box.open(Uint8List.sublistView(sealed, 0, 28)), isNull);
    });

    test('un message n’est pas valable dans une autre boîte', () {
      final box = HostedLinkBox.create().box;
      final other = LinkBox(id: HostedLinkBox.create().box.id, key: box.key);
      expect(other.open(box.seal(_letter)), isNull);
    });

    test('l’identifiant se calcule comme dans link-relay/', () {
      // `boxId` de link-relay/src/router.ts, pour seize octets à 7.
      expect(HostedLinkBox.idOf('BwcHBwcHBwcHBwcHBwcHBw'),
          'U0ecVxFb0UtVND-84jnZUw');
    });

    test('un QR étranger n’est pas une boîte', () {
      for (final raw in [null, '', 'court', '*' * 43, 'A' * 42, 'A' * 44]) {
        expect(LinkBox.parse(raw), isNull, reason: '$raw');
      }
    });
  });

  group('l’attente', () {
    late HostedLinkBox hosted;
    late List<_Socket> sockets;
    late List<Uri> opened;
    late bool down;

    setUp(() {
      hosted = HostedLinkBox.create();
      sockets = [];
      opened = [];
      down = false;
    });

    // Dans la zone de `fakeAsync`, dont ses futurs doivent suivre l'horloge.
    LinkWait newWait() => LinkWait(hosted, open: (url) async {
          opened.add(url);
          if (down) throw StateError('hors ligne');
          sockets.add(_Socket());
          return sockets.last;
        });

    test('le message reçu est acquitté, et la connexion rendue', () {
      fakeAsync((async) {
        final wait = newWait();
        TvLinkPayload? got;
        wait.delivered.then((payload) => got = payload);
        wait.start();
        async.elapse(const Duration(seconds: 1));
        sockets.single.incoming.add(hosted.box.seal(_letter));
        async.elapse(const Duration(seconds: 1));
        expect(got?.serverUrl, 'https://onyx.example');
        expect(got?.viaRelay, isTrue);
        expect(sockets.single.sent, ['ok']);
        expect(sockets.single.closed, isTrue);
        async.elapse(const Duration(hours: 1));
        expect(opened, hasLength(1));
      });
    });

    test('un message illisible libère la boîte sans connecter personne', () {
      fakeAsync((async) {
        final wait = newWait();
        var got = false;
        wait.delivered.then((_) => got = true);
        wait.start();
        async.elapse(const Duration(seconds: 1));
        sockets.single.incoming.add(Uint8List(60));
        async.elapse(const Duration(seconds: 1));
        expect(got, isFalse);
        expect(sockets.single.sent, ['ok']);
        wait.stop();
        async.flushMicrotasks();
      });
    });

    test('rien n’est demandé au passage avant le délai', () {
      fakeAsync((async) {
        final wait = newWait();
        wait.start(const Duration(seconds: 20));
        async.elapse(const Duration(seconds: 19));
        expect(opened, isEmpty);
        wait.stop();
        async.elapse(const Duration(minutes: 1));
        expect(opened, isEmpty);
      });
    });

    test('coupée, elle revient ; en panne, elle espace ses essais', () {
      fakeAsync((async) {
        final wait = newWait();
        wait.start();
        async.elapse(const Duration(seconds: 1));
        sockets.single.incoming.close();
        async.elapse(const Duration(seconds: 4));
        expect(opened, hasLength(2));
        down = true;
        sockets.last.incoming.close();
        async.elapse(const Duration(hours: 8));
        // Une question toutes les deux secondes en aurait fait 14 400.
        expect(opened.length, lessThan(120));
        wait.stop();
        async.flushMicrotasks();
      });
    });
  });

  group('l’offre', () {
    test('le même QR porte l’adresse locale et la boîte', () async {
      final local = _LocalLink();
      final link = RelayedTvLink(local: local, listensLocally: true);
      final offer = await link.start(deviceName: 'Salon');
      final read = TvOffer.parse(offer!.url)!;
      expect(
          read.endpoints.single.toString(), 'http://192.168.1.42:41234/link');
      expect(read.code, 'abc');
      expect(read.box, isNotNull);
      await link.stop();
      expect(local.stopped, isTrue);
    });

    test('le réseau local a vingt secondes d’avance', () {
      fakeAsync((async) {
        var opened = 0;
        final local = _LocalLink();
        final link = RelayedTvLink(
          local: local,
          listensLocally: true,
          wait: (hosted) => LinkWait(hosted, open: (_) async {
            opened++;
            return _Socket();
          }),
        );
        link.start(deviceName: 'Salon');
        async.elapse(const Duration(seconds: 15));
        local.completer.complete(TvLinkPayload.tryParse(_letter)!);
        async.elapse(const Duration(minutes: 5));
        expect(opened, 0);
        TvLinkPayload? got;
        link.linked.then((payload) => got = payload);
        async.flushMicrotasks();
        expect(got?.viaRelay, isFalse);
      });
    });

    test('un écran qui ne peut pas écouter attend aussitôt au passage', () {
      fakeAsync((async) {
        var opened = 0;
        TvLinkOffer? offer;
        final link = RelayedTvLink(
          local: _LocalLink(),
          listensLocally: false,
          wait: (hosted) => LinkWait(hosted, open: (_) async {
            opened++;
            return _Socket();
          }),
        );
        link.start(deviceName: 'TV Samsung du salon').then((o) => offer = o);
        async.elapse(const Duration(seconds: 1));
        expect(opened, 1);
        final read = TvOffer.parse(offer!.url)!;
        expect(read.endpoints, isEmpty);
        expect(read.deviceName, 'TV Samsung du salon');
        // La clé reste derrière le « # » : jamais envoyée au passage.
        expect(Uri.parse(offer!.url).query, isEmpty);
        link.stop();
        async.flushMicrotasks();
      });
    });

    test('sans réseau, il n’y a rien à offrir', () async {
      final link =
          RelayedTvLink(local: _LocalLink(offer: null), listensLocally: true);
      expect(await link.start(deviceName: 'Salon'), isNull);
    });

    test('un QR qui nomme un autre passage est ignoré', () {
      final param = HostedLinkBox.create().box.param;
      expect(TvOffer.parse('${LinkRelay.origin}/#r=$param'), isNotNull);
      expect(TvOffer.parse('https://ailleurs.example/#r=$param'), isNull);
      expect(TvOffer.parse('http://link.tsuky.ovh/#r=$param'), isNull);
      expect(TvOffer.parse('${LinkRelay.origin}/#r=$param&n=%FF'), isNull);
      expect(TvOffer.parse('${LinkRelay.origin}/#section'), isNull);
    });
  });

  group('le lanceur LG', () {
    String fragment(Object body) =>
        base64Url.encode(utf8.encode(jsonEncode(body))).replaceAll('=', '');

    test('remet la session du serveur qui sert la page', () {
      final payload = LauncherLink.parse(
          Uri.parse('https://onyx.example/media/#link=${fragment({
            'token': 'jeton',
            'user': {'id': 7, 'username': 'zoé'},
            // Un lien ne choisit pas le serveur.
            'server': 'https://ailleurs.example',
          })}'))!;
      expect(payload.serverUrl, 'https://onyx.example/media');
      expect(payload.token, 'jeton');
      expect(payload.user.username, 'zoé');
      expect(payload.viaRelay, isFalse);
    });

    test('une adresse abîmée n’ouvre rien', () {
      for (final end in [
        '',
        '#link=',
        '#link=***',
        '#link=${fragment([1])}',
        '#/home'
      ]) {
        expect(
            LauncherLink.parse(Uri.parse('https://onyx.example/$end')), isNull,
            reason: end);
      }
    });
  });

  group('le téléphone', () {
    late _Api api;
    late HostedLinkBox hosted;

    setUp(() {
      api = _Api();
      hosted = HostedLinkBox.create();
    });

    TvLinkCourier courier(
      _Adapter device,
      _Adapter relay, {
      List<Uri> endpoints = const [],
    }) =>
        TvLinkCourier(
          api,
          TvOffer(endpoints: endpoints, code: 'abc', box: hosted.box),
          alive: () => true,
          device: Dio(BaseOptions(validateStatus: (_) => true))
            ..httpClientAdapter = device,
          relay: Dio(BaseOptions(validateStatus: (_) => true))
            ..httpClientAdapter = relay,
        );

    test('livré sur place, rien ne part au passage', () async {
      final device = _Adapter((_) => (200, {'status': 'ok'}));
      final relay = _Adapter((_) => (200, {'waiting': true}));
      final result = await courier(device, relay,
              endpoints: [Uri.parse('http://192.168.1.42:4/link')])
          .deliverLocally();
      expect(result, LocalDelivery.delivered);
      expect(relay.asked, isEmpty);
    });

    test('un refus de l’écran ne se contourne pas par le passage', () async {
      final device = _Adapter((_) => (403, {'error': 'invalid code'}));
      final result = await courier(device, _Adapter((_) => (200, {})),
              endpoints: [Uri.parse('http://192.168.1.42:4/link')])
          .deliverLocally();
      expect(result, LocalDelivery.refused);
    });

    test('aucune session n’est ouverte avant l’accord', () async {
      final it =
          courier(_Adapter((_) => (200, {})), _Adapter((_) => (200, {})));
      expect(await it.deliverLocally(), LocalDelivery.unreachable);
      expect(api.minted, 0);
    });

    test('ce qui part au passage est fermé pour l’écran', () async {
      final relay = _Adapter((_) => (200, {'waiting': true}));
      final result = await courier(_Adapter((_) => (200, {})), relay)
          .deliverByRelay('https://onyx.example');
      expect(result, RelayDelivery.delivered);
      final (request, body) = relay.asked.single;
      expect(request.uri, hosted.box.depositUrl);
      expect(request.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')));
      expect(String.fromCharCodes(body), isNot(contains('session-1')));
      final opened = TvLinkPayload.tryParse(hosted.box.open(body)!)!;
      expect(opened.serverUrl, 'https://onyx.example');
      expect(opened.token, 'session-1');
    });

    test('une coupure renvoie le même message, pas une autre session',
        () async {
      var tries = 0;
      final relay = _Adapter((_) => tries++ == 0
          ? DioExceptionType.receiveTimeout
          : (200, {'waiting': false}));
      final result = await courier(_Adapter((_) => (200, {})), relay)
          .deliverByRelay('https://onyx.example');
      expect(result, RelayDelivery.waiting);
      expect(relay.asked[0].$2, relay.asked[1].$2);
      expect(api.minted, 1);
    });

    test('chaque refus du passage a son nom', () async {
      for (final (status, expected) in [
        (409, RelayDelivery.used),
        (429, RelayDelivery.unavailable),
        (503, RelayDelivery.unavailable),
      ]) {
        final it = courier(_Adapter((_) => (200, {})),
            _Adapter((_) => (status, {'error': 'x'})));
        expect(await it.deliverByRelay('https://onyx.example'), expected);
      }
    });

    test('une session abandonnée est fermée avec son propre jeton', () async {
      final device = _Adapter((_) => (200, {}));
      final it = courier(device, _Adapter((_) => (503, {})));
      await it.deliverByRelay('https://onyx.example');
      await it.discard();
      final (request, _) = device.asked.single;
      expect(request.uri.path, '/api/auth/logout');
      expect(request.headers['Authorization'], 'Bearer session-1');
      await it.discard();
      expect(device.asked, hasLength(1));
    });
  });
}
