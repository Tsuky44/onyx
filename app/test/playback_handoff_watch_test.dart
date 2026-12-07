import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/remote_playback.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/player/hooks/use_playback_handoff.dart';
import 'package:onyx/screens/player/hooks/use_player_controller.dart';
import 'package:onyx/screens/player/playback/playback_session.dart';
import 'package:onyx/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine implements PlaybackSession {
  @override
  bool isPlaying = false;

  @override
  bool isBuffering = false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// Un serveur qui tient encore la lecture pour passée à la télé, tant que le
/// « start » d'ici ne lui est pas arrivé.
class _Server extends ApiClient {
  bool movedToTv = true;
  int questions = 0;

  /// Posés, la réponse attend d'être complétée.
  Completer<void>? slowSignal;
  Completer<void>? slowAnswer;

  @override
  Future<void> reportPlayback({
    required int mediaId,
    required int positionSeconds,
    required int durationSeconds,
    required bool paused,
    required PlayMethod playMethod,
    String quality = '',
    String event = 'progress',
    PlaybackPace? pace,
  }) async {
    await slowSignal?.future;
    if (event == 'start') movedToTv = false;
  }

  @override
  Future<PlaybackHandoff?> getPlaybackHandoff() async {
    questions++;
    final answer =
        movedToTv ? const PlaybackHandoff(deviceName: 'Télé') : null;
    await slowAnswer?.future;
    return answer;
  }
}

void main() {
  late _Server server;
  late PlayerController controller;
  late PlaybackHandoffWatch watch;
  late int pauses;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    controller = PlayerController(session: _Engine());
    pauses = 0;
    watch = PlaybackHandoffWatch(
      api: () => server,
      controller: controller,
      inParty: () => false,
      isLeaving: () => false,
      pause: () => pauses++,
      resume: () {},
      leave: () async {},
    );
  });

  void announceHere() =>
      controller.reporter.announceHere(mediaId: 1, apiClient: server);

  Future<void> finish(WidgetTester tester) async {
    watch.dispose();
    controller.cancelStreams();
    await tester.pump();
  }

  testWidgets('une lecture passée à un autre appareil se met en pause ici',
      (tester) async {
    watch.start();
    await tester.pump(const Duration(seconds: 4));
    expect(pauses, 1);
    expect(watch.handedOffTo, 'Télé');
    await finish(tester);
  });

  // « Reprendre ici » peut attendre derrière le signal du saut : le sondage
  // relisait l'ancien relais et remettait en pause la lecture à peine relancée.
  testWidgets('tant que « Reprendre ici » n’est pas arrivé, rien ne se demande',
      (tester) async {
    watch.start();
    final slow = server.slowSignal = Completer<void>();
    announceHere();
    await tester.pump(const Duration(seconds: 4));
    expect(server.questions, 0);
    expect(pauses, 0);

    server.slowSignal = null;
    slow.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(server.questions, 1);
    expect(pauses, 0, reason: 'le serveur sait que la lecture est ici');
    await finish(tester);
  });

  testWidgets('une réponse demandée avant « Reprendre ici » ne compte pas',
      (tester) async {
    watch.start();
    final slow = server.slowAnswer = Completer<void>();
    await tester.pump(const Duration(seconds: 4));
    expect(server.questions, 1, reason: 'la question est en route');
    announceHere();
    await tester.pump();
    server.slowAnswer = null;
    slow.complete();
    await tester.pump();
    expect(pauses, 0);
    expect(watch.handedOffTo, isNull);
    await finish(tester);
  });
}
