import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/hooks/use_player_media_keys.dart';
import 'package:onyx/screens/player/playback/now_playing.dart';

/// Les commandes de la carte « À l'écoute » (écran verrouillé, centre de
/// contrôle, écouteurs) passent par les mêmes chemins qu'un appui à l'écran.
void main() {
  late bool playing;
  late List<String> calls;
  late PlayerMediaKeysBinding binding;

  setUp(() {
    playing = true;
    calls = [];
    binding = PlayerMediaKeysBinding(
      onPlayPause: () {
        calls.add('toggle');
        playing = !playing;
      },
      onRewind: () => calls.add('rewind'),
      onFastForward: () => calls.add('next'),
      isPlaying: () => playing,
      onSeekRelative: (seconds) => calls.add('relative $seconds'),
      onSeekTo: (seconds) => calls.add('to $seconds'),
      nowPlaying: () => null,
    );
  });

  void send(RemoteMediaCommandKind kind, [double? seconds]) =>
      binding.onRemoteCommand(RemoteMediaCommand(kind, seconds: seconds));

  test('« pause » met en pause une lecture, une seule fois', () {
    send(RemoteMediaCommandKind.pause);
    send(RemoteMediaCommandKind.pause);
    expect(calls, ['toggle']);
    expect(playing, isFalse);
  });

  test('« lecture » relance une pause et ne défait pas une lecture', () {
    playing = false;
    send(RemoteMediaCommandKind.play);
    send(RemoteMediaCommandKind.play);
    expect(calls, ['toggle']);
    expect(playing, isTrue);
  });

  test('la bascule des écouteurs bascule toujours', () {
    send(RemoteMediaCommandKind.togglePlayPause);
    send(RemoteMediaCommandKind.togglePlayPause);
    expect(calls, ['toggle', 'toggle']);
  });

  test('les sauts restent des sauts, jamais l’épisode suivant', () {
    send(RemoteMediaCommandKind.skip, 10);
    send(RemoteMediaCommandKind.skip, -10);
    send(RemoteMediaCommandKind.skip, 0);
    expect(calls, ['relative 10', 'relative -10']);
  });

  test('la barre de la carte vise une position absolue', () {
    send(RemoteMediaCommandKind.seekTo, 1234.6);
    send(RemoteMediaCommandKind.seekTo, -3);
    send(RemoteMediaCommandKind.seekTo, double.nan);
    send(RemoteMediaCommandKind.seekTo);
    expect(calls, ['to 1235', 'to 0']);
  });
}
