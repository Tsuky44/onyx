import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/media_subtitle_track.dart';
import 'package:onyx/models/media_tracks.dart';
import 'package:onyx/models/remote_control.dart';
import 'package:onyx/models/remote_state.dart';
import 'package:onyx/screens/player/hooks/remote_player_tracks.dart';
import 'package:onyx/screens/player/playback/playback_session.dart';
import 'package:onyx/services/remote_state_publisher.dart';

/// Ce que la télé montre d'elle à la télécommande du téléphone : l'état
/// publié, et ses pistes. Voir docs/telecommande-telephone.md.

const _dune = RemoteMediaInfo(id: 7, title: 'Dune');

RemotePlayerState _playing(int seconds, {double rate = 1}) => RemotePlayerState(
      playback: RemotePlayerPhase.playing,
      media: _dune,
      position: Duration(seconds: seconds),
      duration: const Duration(hours: 2),
      rate: rate,
    );

MediaAudioTrack _audio(int index, String lang) => MediaAudioTrack(
    index: index, typedIndex: index, codec: 'aac', language: lang);

void main() {
  group('la phase suit la demande avant le moteur', () {
    RemotePlayerPhase phase(
            {bool ready = true,
            required bool wantsPlay,
            bool waiting = false}) =>
        RemotePlayerPhase.of(
            ready: ready, wantsPlay: wantsPlay, waiting: waiting);

    test('avant la première image, la télé démarre', () {
      expect(phase(ready: false, wantsPlay: true), RemotePlayerPhase.starting);
      expect(phase(ready: false, wantsPlay: false), RemotePlayerPhase.starting);
    });

    test('en pause qui cherche, la télé reste en pause', () {
      // Dite « en tampon », elle faisait envoyer « pause » par le bouton
      // lecture du téléphone : +10 s puis lecture la laissait arrêtée.
      expect(phase(wantsPlay: false, waiting: true), RemotePlayerPhase.paused);
      expect(phase(wantsPlay: false), RemotePlayerPhase.paused);
    });

    test('en lecture, une attente se dit en tampon', () {
      expect(
          phase(wantsPlay: true, waiting: true), RemotePlayerPhase.buffering);
      expect(phase(wantsPlay: true), RemotePlayerPhase.playing);
    });
  });

  group('le relevé ne republie que ce qui change', () {
    test('une position qui avance au rythme annoncé ne republie pas', () {
      expect(
          RemoteStatePublisher.changed(
              _playing(10), _playing(14), const Duration(seconds: 4)),
          isFalse);
    });

    test('un saut de position republie', () {
      expect(
          RemoteStatePublisher.changed(
              _playing(10), _playing(70), const Duration(seconds: 4)),
          isTrue);
      expect(
          RemoteStatePublisher.changed(_playing(10, rate: 0),
              _playing(14, rate: 0), const Duration(seconds: 4)),
          isTrue,
          reason: 'en pause, la position ne doit pas bouger');
    });

    test('une question, une piste ou une pause republient', () {
      final asked = RemotePlayerState(
        playback: RemotePlayerPhase.playing,
        media: _dune,
        position: const Duration(seconds: 10),
        rate: 1,
        duration: const Duration(hours: 2),
        prompt: RemotePrompt.nextUp,
        promptSeconds: 8,
      );
      expect(RemoteStatePublisher.changed(_playing(10), asked, Duration.zero),
          isTrue);
      final withTrack = RemotePlayerState(
        playback: RemotePlayerPhase.playing,
        media: _dune,
        position: const Duration(seconds: 10),
        rate: 1,
        duration: const Duration(hours: 2),
        audio: const [RemoteTrack(id: 'a0', label: 'Français')],
      );
      expect(
          RemoteStatePublisher.changed(_playing(10), withTrack, Duration.zero),
          isTrue);
      expect(
          RemoteStatePublisher.changed(
              _playing(10), _playing(10, rate: 0), Duration.zero),
          isTrue);
    });

    // `testWidgets` pour son horloge factice : `pump` fait tourner le relevé.
    testWidgets('il publie au départ, puis seulement au changement',
        (tester) async {
      final sent = <RemotePlayerState>[];
      var now = RemotePlayerState.idle;
      final publisher = RemoteStatePublisher(
        publish: (state) async => sent.add(state),
        sample: () => now,
      );
      publisher.start();
      await tester.pump(const Duration(seconds: 2));
      expect(sent, [RemotePlayerState.idle]);
      now = _playing(0, rate: 0);
      await tester.pump(const Duration(seconds: 2));
      expect(sent.length, 2);
      publisher.stop();
      now = RemotePlayerState.idle;
      await tester.pump(const Duration(seconds: 2));
      expect(sent.length, 2, reason: 'arrêté, il ne relève plus');
    });

    testWidgets('un envoi raté se retente au relevé suivant', (tester) async {
      var calls = 0;
      final publisher = RemoteStatePublisher(
        publish: (state) async {
          calls++;
          if (calls == 1) throw StateError('hors ligne');
        },
        sample: () => _playing(0, rate: 0),
      );
      publisher.start();
      await tester.pump(const Duration(milliseconds: 500));
      expect(calls, 2);
      await tester.pump(const Duration(seconds: 2));
      expect(calls, 2, reason: 'publié une fois, plus rien ne change');
      publisher.stop();
    });
  });

  group('l’état part toujours dans les bornes du serveur', () {
    test('sans titre, un lecteur part au repos', () {
      const state = RemotePlayerState(playback: RemotePlayerPhase.starting);
      expect(state.toJson(), {'playback': 'idle'});
    });

    test('textes coupés, pistes comptées, une seule choisie', () {
      final state = RemotePlayerState(
        playback: RemotePlayerPhase.playing,
        media: RemoteMediaInfo(id: 7, title: 'é' * 400),
        rate: 16,
        audio: [
          for (var i = 0; i < 80; i++)
            RemoteTrack(id: 'a$i', label: 'Piste', selected: i < 2),
        ],
        prompt: RemotePrompt.nextUp,
        promptSeconds: 9000,
      );
      final json = state.toJson();
      expect((json['media'] as Map)['title'], 'é' * 300);
      expect(json['rate'], 4.0);
      expect(json['prompt_seconds'], 600);
      final audio = json['audio'] as List;
      expect(audio.length, 64);
      expect(audio.where((t) => (t as Map)['selected'] == true).length, 1);
      expect((audio.first as Map)['selected'], isTrue);
    });
  });

  group('les pistes, comme le menu du lecteur', () {
    test('l’audio du serveur se désigne par son rang', () {
      final server = [_audio(0, 'fre'), _audio(1, 'jpn')];
      final tracks = remoteAudioTracks(
          server: server,
          selectedIndex: 1,
          engine: const [],
          engineCurrent: null);
      expect(tracks.map((t) => t.id), ['a0', 'a1']);
      expect(tracks.map((t) => t.selected), [false, true]);
      final choice = remoteAudioChoice('a1', server: server, engine: const []);
      expect(choice, isA<ServerAudioChoice>());
      expect((choice! as ServerAudioChoice).index, 1);
      expect(remoteAudioChoice('a5', server: server, engine: const []), isNull);
    });

    test('sans liste du serveur, les pistes du fichier', () {
      const engine = [
        PlaybackTrack(id: 'no'),
        PlaybackTrack(id: '1', language: 'fre'),
        PlaybackTrack(id: '2', title: 'Commentaire'),
      ];
      final tracks = remoteAudioTracks(
          server: null,
          selectedIndex: 0,
          engine: engine,
          engineCurrent: engine[2]);
      expect(tracks.map((t) => t.id), ['m1', 'm2']);
      expect(tracks.last.selected, isTrue);
      expect(tracks.last.label, 'Commentaire');
      final choice = remoteAudioChoice('m1', server: null, engine: engine);
      expect((choice! as EngineTrackChoice).track, engine[1]);
    });

    test('les sous-titres du serveur, et vide pour les désactiver', () {
      final server = [
        MediaSubtitleTrack(lang: 'fre', name: 'Français'),
        MediaSubtitleTrack(lang: 'eng', name: 'English'),
      ];
      final tracks = remoteSubtitleTracks(
          embedded: false,
          server: server,
          serverSelected: 'eng',
          engine: const [],
          engineCurrent: null);
      expect(tracks.map((t) => t.id), ['lfre', 'leng']);
      expect(tracks.map((t) => t.selected), [false, true]);
      final on = remoteSubtitleChoice('lfre',
          embedded: false, server: server, engine: const []);
      expect((on! as ServerSubtitleChoice).lang, 'fre');
      final off = remoteSubtitleChoice('',
          embedded: false, server: server, engine: const []);
      expect((off! as ServerSubtitleChoice).lang, isNull);
      expect(
          remoteSubtitleChoice('lita',
              embedded: false, server: server, engine: const []),
          isNull);
    });

    test('les sous-titres du fichier : désactiver choisit sa piste « no »', () {
      const engine = [
        PlaybackTrack(id: 'auto'),
        PlaybackTrack(id: 'no'),
        PlaybackTrack(id: '3', language: 'fre'),
      ];
      final tracks = remoteSubtitleTracks(
          embedded: true,
          server: const [],
          serverSelected: null,
          engine: engine,
          engineCurrent: engine[1]);
      expect(tracks.map((t) => t.id), ['m3']);
      expect(tracks.single.selected, isFalse);
      final off = remoteSubtitleChoice('',
          embedded: true, server: const [], engine: engine);
      expect((off! as EngineTrackChoice).track, engine[1]);
    });

    test('un identifiant qui ne voyage pas n’est pas proposé', () {
      final tracks = remoteAudioTracks(
          server: null,
          selectedIndex: 0,
          engine: const [PlaybackTrack(id: 'piste une')],
          engineCurrent: null);
      expect(tracks, isEmpty);
    });
  });
}
