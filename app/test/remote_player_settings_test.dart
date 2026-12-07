import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/media_tracks.dart';
import 'package:onyx/models/remote_state.dart';
import 'package:onyx/screens/player/hooks/remote_player_settings.dart';
import 'package:onyx/screens/player/playback/sleep_timer.dart';
import 'package:onyx/screens/player/video_display_mode.dart';

/// Les réglages du lecteur que la télécommande du téléphone change : ce que
/// la télé en annonce, et le choix qu'un identifiant reçu redevient.

const _tiers = [
  QualityTier(
      key: '1080p', label: '1080p · 8 Mb/s', height: 1080, bitrateBps: 0),
  QualityTier(key: '720p', label: '720p · 4 Mb/s', height: 720, bitrateBps: 0),
];

void main() {
  group('qualité', () {
    RemoteSetting quality({bool auto = false, String? current}) =>
        remoteQualitySetting(
          autoAvailable: true,
          auto: auto,
          current: current,
          direct: (label: 'Direct', detail: 'Le fichier tel quel'),
          tiers: _tiers,
        );

    test('l’Auto dit ce qu’il joue, et une seule ligne est cochée', () {
      final setting = quality(auto: true, current: '720p');
      expect(setting.choices.map((c) => c.id),
          ['auto', 'direct', '1080p', '720p']);
      expect(setting.selected?.id, 'auto');
      expect(setting.selected?.detail, '720p · 4 Mb/s');
    });

    test('le fichier tel quel est choisi quand aucun barreau ne l’est', () {
      expect(quality().selected?.id, 'direct');
      expect(quality(current: '1080p').selected?.id, '1080p');
    });

    test('un identifiant redevient le choix du menu', () {
      ({bool auto, String? key})? choose(String id, {bool direct = true}) =>
          remoteQualityChoice(id,
              autoAvailable: true, directOffered: direct, tiers: _tiers);
      expect(choose('auto'), (auto: true, key: null));
      expect(choose('direct'), (auto: false, key: null));
      expect(choose('720p'), (auto: false, key: '720p'));
      expect(choose('4K'), isNull, reason: 'un barreau que ce titre n’a pas');
      expect(choose('direct', direct: false), isNull,
          reason: 'le navigateur n’ouvre pas le fichier tel quel');
    });
  });

  test('la vitesse voyage sans ses zéros et revient à la même valeur', () {
    const rates = [0.75, 1.0, 1.25, 2.0];
    final setting = remoteSpeedSetting(rate: 1.25, rates: rates);
    expect(setting.choices.map((c) => c.id), ['0.75', '1', '1.25', '2']);
    expect(setting.selected?.id, '1.25');
    expect(remoteSpeedChoice('2', rates: rates), 2.0);
    expect(remoteSpeedChoice('3', rates: rates), isNull);
  });

  test('le cadrage voyage par le nom du mode', () {
    final setting = remoteDisplaySetting(VideoDisplayMode.fillHeight);
    expect(setting.selected?.id, 'fillHeight');
    expect(remoteDisplayChoice('fill'), VideoDisplayMode.fill);
    expect(remoteDisplayChoice('stretch'), isNull);
  });

  group('minuterie', () {
    tearDown(SleepTimer.instance.cancel);

    test('le compte en épisodes ne se propose que devant un épisode', () {
      final film = remoteSleepSetting(SleepTimer.instance, episodes: false);
      expect(film.choices.any((c) => c.id.startsWith('e')), isFalse);
      expect(film.selected?.id, 'off');
      final episode = remoteSleepSetting(SleepTimer.instance, episodes: true);
      expect(episode.choices.where((c) => c.id.startsWith('e')).length,
          SleepTimer.episodeChoices.length);
    });

    test('un identifiant redevient l’arrêt, des épisodes ou une durée', () {
      final minutes = SleepTimer.choices.first.inMinutes;
      expect(remoteSleepChoice('off', episodes: true),
          (episodes: null, duration: null));
      expect(remoteSleepChoice('e2', episodes: true),
          (episodes: 2, duration: null));
      expect(remoteSleepChoice('e2', episodes: false), isNull);
      expect(remoteSleepChoice('m$minutes', episodes: false),
          (episodes: null, duration: Duration(minutes: minutes)));
      expect(remoteSleepChoice('m7', episodes: false), isNull);
      expect(remoteSleepChoice('x', episodes: true), isNull);
    });

    test('la durée choisie est cochée', () {
      final choice = SleepTimer.choices.first;
      SleepTimer.instance.start(choice);
      final setting = remoteSleepSetting(SleepTimer.instance, episodes: false);
      expect(setting.selected?.id, 'm${choice.inMinutes}');
      expect(setting.selected?.detail, isNotEmpty,
          reason: 'le temps qui reste');
    });
  });

  test('l’état garde chaque réglage une fois, et ignore un réglage inconnu',
      () {
    const state = RemotePlayerState(
      playback: RemotePlayerPhase.playing,
      media: RemoteMediaInfo(id: 3, title: 'Dune'),
      settings: [
        RemoteSetting(key: RemoteSettingKey.speed, choices: [
          RemoteTrack(id: '1', label: 'Normale', selected: true),
        ]),
        RemoteSetting(key: RemoteSettingKey.speed, choices: []),
      ],
    );
    final json = state.toJson();
    expect((json['settings'] as List).length, 1);
    (json['settings'] as List).add({'setting': 'volume', 'choices': []});
    final back = RemotePlayerState.fromJson(json);
    expect(back.settings.single.key, RemoteSettingKey.speed);
    expect(back.setting(RemoteSettingKey.speed)?.selected?.label, 'Normale');
  });
}
