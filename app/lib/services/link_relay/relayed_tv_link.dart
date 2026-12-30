import 'dart:async';

import '../tv_link.dart';
import '../tv_link_host.dart';
import 'link_box.dart';
import 'link_wait.dart';

/// L'offre d'un écran à connecter : le réseau local d'abord, le passage
/// seulement quand il est la seule voie.
///
/// Un seul QR porte les deux. Le téléphone essaie l'adresse locale et ne se
/// tourne vers le passage que si elle ne répond pas. L'écran, lui, ne peut pas
/// savoir laquelle servira : il n'ouvre la sienne qu'après [patience], le temps
/// qu'une connexion à la maison se fasse sans rien demander au passage.
///
/// Un téléviseur Samsung est une page web, qui ne peut rien recevoir du réseau
/// local : le passage est sa seule voie, et il attend aussitôt.
class RelayedTvLink implements TvLinkSession {
  RelayedTvLink({
    TvLinkSession? local,
    LinkWait Function(HostedLinkBox)? wait,
    bool? listensLocally,
    this.patience = const Duration(seconds: 20),
  })  : _local = local ?? TvLinkHost(),
        _newWait = wait ?? LinkWait.new,
        _listensLocally = listensLocally ?? TvLinkHost.isSupported;

  final TvLinkSession _local;
  final LinkWait Function(HostedLinkBox) _newWait;
  final bool _listensLocally;
  final Duration patience;

  final Completer<TvLinkPayload> _linked = Completer<TvLinkPayload>();
  LinkWait? _wait;

  @override
  Future<TvLinkPayload> get linked => _linked.future;

  @override
  Future<TvLinkOffer?> start({required String deviceName}) async {
    final hosted = HostedLinkBox.create();
    TvLinkOffer offer;
    if (_listensLocally) {
      final local = await _local.start(deviceName: deviceName);
      // Pas d'adresse, pas de réseau : le passage ne répondrait pas non plus.
      if (local == null) return null;
      offer = TvLinkOffer(
        url: '${local.url}&r=${hosted.box.param}',
        host: local.host,
        port: local.port,
      );
      unawaited(_local.linked.then(_complete, onError: _fail));
    } else {
      final origin = Uri.parse(LinkRelay.origin);
      final name = Uri.encodeQueryComponent(deviceName);
      offer = TvLinkOffer(
        // Derrière le « # » : l'appareil photo qui ouvrirait cette adresse
        // n'envoie pas la clé au passage.
        url: '${LinkRelay.origin}/#r=${hosted.box.param}&n=$name',
        host: origin.host,
        port: origin.port,
      );
    }

    final wait = _wait = _newWait(hosted);
    unawaited(wait.delivered.then(_complete, onError: _fail));
    wait.start(_listensLocally ? patience : Duration.zero);
    return offer;
  }

  void _complete(TvLinkPayload payload) {
    if (_linked.isCompleted) return;
    _linked.complete(payload);
    unawaited(stop());
  }

  void _fail(Object error, StackTrace stack) {
    if (!_linked.isCompleted) _linked.completeError(error, stack);
  }

  @override
  Future<void> stop() async {
    await _wait?.stop();
    await _local.stop();
  }
}
