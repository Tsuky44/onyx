import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:onyx/services/tv_link_delivery.dart';

final _tv = Uri.parse('http://192.168.1.42:41234/link');
final _vpn = Uri.parse('http://10.0.0.4:41234/link');

/// Un appareil qui répond selon un script : un code HTTP, ou une panne.
class _Device {
  _Device(this.answers);

  final List<Object> answers;
  final List<Uri> asked = [];
  Duration clock = Duration.zero;
  bool alive = true;

  Future<bool> deliver(List<Uri> endpoints) => TvLinkDelivery(
        endpoints: endpoints,
        alive: () => alive,
        elapsed: () => clock,
        wait: (pause) async => clock += pause,
        post: (endpoint) async {
          asked.add(endpoint);
          final answer = answers.length > 1 ? answers.removeAt(0) : answers.first;
          if (answer is int) return answer;
          throw DioException(
            requestOptions: RequestOptions(),
            type: answer as DioExceptionType,
          );
        },
      ).run();
}

void main() {
  test('un premier envoi refusé par le réseau est retenté sans rescanner',
      () async {
    // iPhone : refusé tant que la demande d'accès au réseau local est ouverte.
    final device = _Device([
      DioExceptionType.connectionError,
      DioExceptionType.connectionError,
      200,
    ]);
    expect(await device.deliver([_tv]), isTrue);
    expect(device.asked, hasLength(3));
  });

  test('chaque tour essaie toutes les adresses, dans l’ordre', () async {
    final device = _Device([
      DioExceptionType.connectionTimeout,
      DioExceptionType.connectionTimeout,
      200,
    ]);
    expect(await device.deliver([_tv, _vpn]), isTrue);
    expect(device.asked, [_tv, _vpn, _tv]);
  });

  test('un refus de l’appareil ne se retente pas', () async {
    final device = _Device([403]);
    expect(await device.deliver([_tv, _vpn]), isFalse);
    expect(device.asked, [_tv]);
  });

  test('« déjà connecté » après un envoi sans réponse vaut un succès',
      () async {
    final device = _Device([DioExceptionType.receiveTimeout, 409]);
    expect(await device.deliver([_tv]), isTrue);

    // Sans envoi précédent, c'est quelqu'un d'autre qui l'a connecté.
    expect(await _Device([409]).deliver([_tv]), isFalse);
  });

  test('personne ne répond : l’erreur remonte une fois le délai passé',
      () async {
    final device = _Device([DioExceptionType.connectionError]);
    await expectLater(
        device.deliver([_tv]), throwsA(isA<DioException>()));
    expect(device.clock, const Duration(seconds: 15));
  });

  test('l’écran quitté, aucune session ne part plus', () async {
    final device = _Device([200])..alive = false;
    expect(await device.deliver([_tv]), isFalse);
    expect(device.asked, isEmpty);
  });
}
