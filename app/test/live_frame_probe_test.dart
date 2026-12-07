import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/live_frame_probe.dart';
import 'package:onyx/screens/player/playback/playback_session.dart';

/// Le compte d'images qui juge une image arrêtée ne vient que d'un moteur
/// qui le relève en direct, sur un écran vu.
void main() {
  test('un moteur qui compte en direct est lu', () async {
    final session = _Session(
        const PlaybackDiagnostics(renderedFrames: 240, liveFrameCount: true));
    final probe = LiveFrameProbe(session: () => session, visible: () => true);
    expect(await probe.read(), 240);
  });

  test('mpv (le total du fichier) n’est lu qu’une fois, puis plus interrogé',
      () async {
    final session = _Session(const PlaybackDiagnostics(renderedFrames: 140000));
    final probe = LiveFrameProbe(session: () => session, visible: () => true);
    expect(await probe.read(), isNull);
    expect(await probe.read(), isNull);
    expect(session.reads, 1);
  });

  test('en arrière-plan, la surface est rendue : rien n’est lu', () async {
    final session = _Session(
        const PlaybackDiagnostics(renderedFrames: 240, liveFrameCount: true));
    final probe = LiveFrameProbe(session: () => session, visible: () => false);
    expect(await probe.read(), isNull);
    expect(session.reads, 0);
  });

  test('zéro image : le rendu vidéo n’a pas commencé, rien à juger', () async {
    final session = _Session(
        const PlaybackDiagnostics(renderedFrames: 0, liveFrameCount: true));
    final probe = LiveFrameProbe(session: () => session, visible: () => true);
    expect(await probe.read(), isNull);
  });
}

class _Session implements PlaybackSession {
  _Session(this.info);

  final PlaybackDiagnostics info;
  int reads = 0;

  @override
  Future<PlaybackDiagnostics> readDiagnostics() async {
    reads++;
    return info;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
