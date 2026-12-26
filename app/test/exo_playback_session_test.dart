@TestOn('vm')
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/exo_playback_session.dart';

/// Une commande n'est finie que quand le natif a répondu.
///
/// `_run` lançait l'action sans l'attendre : une ouverture refusée passait pour
/// réussie, et son erreur remontait sans preneur au lieu d'atteindre le
/// `try/catch` du contrôleur.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const api = 'dev.flutter.pigeon.onyx_player_android.OnyxPlayerApi';
  const codec = StandardMessageCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answer(String method, List<Object?> Function() reply) =>
      messenger.setMockMessageHandler(
          '$api.$method', (_) async => codec.encodeMessage(reply()));

  setUp(() {
    answer('create', () => [1]);
    messenger.setMockMethodCallHandler(
        const MethodChannel(
            'dev.flutter.pigeon.onyx_player_android.OnyxPlayerEventApi.statusChanged'),
        (_) async => null);
  });

  test('l’échec d’une ouverture atteint celui qui l’attend', () async {
    answer('open', () => ['IllegalStateException', 'source refusée', null]);
    final session = ExoPlaybackSession();

    await expectLater(session.open('http://onyx.test/stream'),
        throwsA(isA<PlatformException>()));
  });

  test('une ouverture acceptée se termine sans erreur', () async {
    answer('open', () => [null]);
    final session = ExoPlaybackSession();

    await expectLater(session.open('http://onyx.test/stream'), completes);
  });
}
