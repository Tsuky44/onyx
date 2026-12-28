@TestOn('vm')
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/aether_standby.dart';
import 'package:onyx/screens/player/playback_profile.dart';

/// Sur un appareil Apple, l'épisode suivant n'avance que des octets, et chacun
/// ne rend que les siens.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <(String, List<Object?>)>[];

  setUp(() {
    calls.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final method in ['preload', 'cancelPreload']) {
      final channel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.onyx_player_apple.OnyxApplePlayerApi.$method',
        const StandardMessageCodec(),
      );
      messenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
        calls.add((method, message! as List<Object?>));
        return <Object?>[null];
      });
      addTearDown(
        () => messenger.setMockDecodedMessageHandler<Object?>(channel, null),
      );
    }
  });

  test('le début du fichier est gardé, puis rendu une seule fois', () async {
    const url = 'http://onyx.test/stream/2?ticket=x';
    final standby = AetherStandby();
    await standby.open(url, audioPriorities: const ['fr']);
    expect(standby.session, isNull, reason: 'aucun second moteur');

    await standby.discard();
    await standby.discard();
    expect(calls.map((call) => call.$1), ['preload', 'cancelPreload']);
    expect(calls.first.$2, [url, PlaybackProfiles.current.standbyBytes]);
    expect(calls.last.$2, [url]);
  });

  test('un épisode téléchargé n’a rien à avancer', () async {
    final standby = AetherStandby();
    await standby.open('/films/b.mkv', audioPriorities: const []);
    await standby.discard();
    expect(calls, isEmpty);
  });
}
