import 'package:flutter/painting.dart' show BoxFit;
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/playback_session.dart';
import 'package:onyx/screens/player/playback/tizen_avplay_parser.dart';

void main() {
  group('parseAvPlayAudioTracks', () {
    test('extrait uniquement les pistes AUDIO avec index et métadonnées JSON',
        () {
      final tracks = parseAvPlayAudioTracks([
        {
          'type': 'VIDEO',
          'index': 0,
          'extra_info': '{"Width":"3840","Height":"2160"}',
        },
        {
          'type': 'AUDIO',
          'index': 1,
          'extra_info': '{"language":"fre","title":"Français 5.1"}',
        },
        {
          'type': 'AUDIO',
          'index': 2,
          'extra_info': '{"language":"eng"}',
        },
        {
          'type': 'TEXT',
          'index': 3,
          'extra_info': '{"track_lang":"fre"}',
        },
      ]);

      expect(tracks, hasLength(2));
      expect(tracks[0].id, '1');
      expect(tracks[0].language, 'fre');
      expect(tracks[0].title, 'Français 5.1');
      expect(tracks[1].id, '2');
      expect(tracks[1].language, 'eng');
      expect(tracks[1].title, isNull);
    });

    test('tolère un extra_info mal formé sans planter', () {
      final tracks = parseAvPlayAudioTracks([
        {'type': 'AUDIO', 'index': 0, 'extra_info': 'not-json'},
      ]);
      expect(tracks, hasLength(1));
      expect(tracks.first.id, '0');
      expect(tracks.first.language, isNull);
    });
  });

  group('avPlayMissedStart', () {
    const target = Duration(minutes: 40);

    test('accepte l’image clé qui précède le point de reprise', () {
      expect(
          avPlayMissedStart(
              target: target, position: target - const Duration(seconds: 9)),
          isFalse);
      expect(avPlayMissedStart(target: target, position: target), isFalse);
    });

    test('voit un téléviseur parti du début du film', () {
      expect(
          avPlayMissedStart(
              target: target, position: const Duration(milliseconds: 500)),
          isTrue);
    });
  });

  group('parseAvPlayVideoParams', () {
    test('lit la résolution et le rapport d’aspect depuis la piste VIDEO', () {
      final params = parseAvPlayVideoParams([
        {
          'type': 'VIDEO',
          'index': 0,
          'extra_info': '{"Width":"3840","Height":"2160"}',
        },
      ]);
      expect(params.width, 3840);
      expect(params.height, 2160);
      expect(params.aspect, closeTo(16 / 9, 0.001));
    });

    test('renvoie unknown quand aucune dimension valide n’est présente', () {
      final params = parseAvPlayVideoParams([
        {'type': 'AUDIO', 'index': 1, 'extra_info': '{"language":"fre"}'},
      ]);
      expect(params.width, isNull);
      expect(params.height, isNull);
    });
  });

  group('pickPreferredAvPlayAudioTrack', () {
    const tracks = [
      PlaybackTrack(id: '0', language: 'eng', title: 'English'),
      PlaybackTrack(id: '1', language: 'fre', title: 'Français'),
    ];

    test('choisit la première langue qui correspond dans l’ordre de priorité',
        () {
      final chosen = pickPreferredAvPlayAudioTrack(tracks, ['fr', 'fre', 'eng']);
      expect(chosen?.id, '1');
    });

    test('renvoie null si aucune préférence ne correspond', () {
      expect(pickPreferredAvPlayAudioTrack(tracks, ['jpn']), isNull);
    });
  });

  group('avPlayDisplayMethod', () {
    test('mappe cover/fill en plein écran et le reste en letterbox', () {
      expect(avPlayDisplayMethod(BoxFit.cover), 'PLAYER_DISPLAY_MODE_FULL_SCREEN');
      expect(avPlayDisplayMethod(BoxFit.fill), 'PLAYER_DISPLAY_MODE_FULL_SCREEN');
      expect(avPlayDisplayMethod(BoxFit.contain), 'PLAYER_DISPLAY_MODE_LETTER_BOX');
    });
  });

  group('classifyAvPlayError', () {
    test('un format refusé bascule en unsupported pour déclencher le repli HLS',
        () {
      expect(
        classifyAvPlayError('PLAYER_ERROR_NOT_SUPPORTED_FILE'),
        PlaybackFailureKind.unsupported,
      );
      expect(
        classifyAvPlayError('PLAYER_ERROR_NOT_SUPPORTED_FORMAT'),
        PlaybackFailureKind.unsupported,
      );
    });

    test('une coupure réseau reste une erreur de source récupérable', () {
      expect(
        classifyAvPlayError('PLAYER_ERROR_CONNECTION_FAILED'),
        PlaybackFailureKind.source,
      );
      expect(
        classifyAvPlayError('PLAYER_ERROR_HTTP_TIMEOUT'),
        PlaybackFailureKind.source,
      );
    });
  });
}
