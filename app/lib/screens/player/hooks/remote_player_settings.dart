import 'dart:async';

import '../../../l10n/tr.dart';
import '../../../models/media_tracks.dart';
import '../../../models/remote_state.dart';
import '../playback/sleep_timer.dart';
import '../player_menu_choices.dart';
import '../video_display_mode.dart';
import '../widgets/direct_source_label.dart';
import 'use_player_controller.dart';

/// Les réglages du menu à roue crantée (qualité, vitesse, cadrage, minuterie)
/// tels que la télécommande les montre, et le chemin inverse : un identifiant
/// reçu redevient le choix que ferait ce menu
/// (`onyx_settings_menu_sections.dart`). Les pistes ont leur propre fichier,
/// `remote_player_tracks.dart`.
///
/// Les identifiants sont courts et stables d'une version à l'autre : `auto`,
/// `direct` ou la clé du barreau pour la qualité ; la vitesse sans ses zéros
/// (`1.25`) ; le nom du mode d'image ; `off`, `e` + épisodes ou `m` + minutes
/// pour la minuterie.

final _wireId = RegExp(r'^[A-Za-z0-9._:-]{1,64}$');

const _auto = 'auto';
const _direct = 'direct';
const _sleepOff = 'off';

/// La qualité de [controller], comme le menu la propose.
RemoteSetting remotePlayerQuality(
  PlayerController controller, {
  required bool directOffered,
}) {
  final direct = directSourceLabel(
    local: controller.isLocalPlayback,
    streamSubtitle: tr('Le fichier tel quel'),
  );
  return remoteQualitySetting(
    autoAvailable: controller.autoQualityAvailable,
    auto: controller.isAutoQuality,
    current: controller.currentQuality,
    direct: directOffered
        ? (
            label: direct.label,
            detail: controller.directPlayHasWrongColours
                ? tr('Couleurs incorrectes sur cet appareil')
                : direct.subtitle,
          )
        : null,
    tiers: PlayerMenuChoices.qualityTiers(controller.mediaTracks),
  );
}

/// Applique à [controller] le choix de qualité [id], comme le menu.
void applyRemoteQuality(
  PlayerController controller,
  String id, {
  required bool directOffered,
}) {
  final choice = remoteQualityChoice(id,
      autoAvailable: controller.autoQualityAvailable,
      directOffered: directOffered,
      tiers: PlayerMenuChoices.qualityTiers(controller.mediaTracks));
  if (choice == null) return;
  if (choice.auto) {
    if (!controller.isAutoQuality) controller.chooseAutoQuality();
  } else if (controller.isAutoQuality ||
      controller.currentQuality != choice.key) {
    unawaited(controller.chooseQuality(choice.key));
  }
}

/// La qualité, comme le menu la propose. [direct] nul : la lecture du fichier
/// tel quel n'est pas offerte (navigateur).
RemoteSetting remoteQualitySetting({
  required bool autoAvailable,
  required bool auto,
  required String? current,
  required ({String label, String detail})? direct,
  required List<QualityTier> tiers,
}) {
  String playing() {
    if (current == null) return direct?.label ?? '';
    for (final tier in tiers) {
      if (tier.key == current) return tier.label;
    }
    return current == '2160p' ? '4K' : current;
  }

  return RemoteSetting(key: RemoteSettingKey.quality, choices: [
    if (autoAvailable)
      RemoteTrack(
        id: _auto,
        label: tr('Auto'),
        detail: auto ? playing() : tr('S’adapte à la connexion'),
        selected: auto,
      ),
    if (direct != null)
      RemoteTrack(
        id: _direct,
        label: direct.label,
        detail: direct.detail,
        selected: !auto && current == null,
      ),
    for (final tier in tiers)
      if (_wireId.hasMatch(tier.key) &&
          tier.key != _auto &&
          tier.key != _direct)
        RemoteTrack(
          id: tier.key,
          label: tier.resolutionLabel,
          detail: tier.bitrateLabel ?? '',
          selected: !auto && current == tier.key,
        ),
  ]);
}

/// Le choix de qualité que désigne [id] : l'Auto, ou un barreau (`null` : le
/// fichier tel quel). Null s'il ne désigne plus rien.
({bool auto, String? key})? remoteQualityChoice(
  String id, {
  required bool autoAvailable,
  required bool directOffered,
  required List<QualityTier> tiers,
}) {
  if (id == _auto) return autoAvailable ? (auto: true, key: null) : null;
  if (id == _direct) return directOffered ? (auto: false, key: null) : null;
  return tiers.any((tier) => tier.key == id) ? (auto: false, key: id) : null;
}

/// La vitesse de lecture, parmi [rates].
RemoteSetting remoteSpeedSetting({
  required double rate,
  required List<double> rates,
}) =>
    RemoteSetting(key: RemoteSettingKey.speed, choices: [
      for (final r in rates)
        RemoteTrack(
          id: PlayerMenuChoices.trimRate(r),
          label: PlayerMenuChoices.rateLabel(r),
          selected: r == rate,
        ),
    ]);

/// La vitesse que désigne [id], si [rates] la propose.
double? remoteSpeedChoice(String id, {required List<double> rates}) {
  for (final rate in rates) {
    if (PlayerMenuChoices.trimRate(rate) == id) return rate;
  }
  return null;
}

/// Le cadrage de l'image.
RemoteSetting remoteDisplaySetting(VideoDisplayMode current) =>
    RemoteSetting(key: RemoteSettingKey.display, choices: [
      for (final mode in VideoDisplayMode.values)
        RemoteTrack(
          id: mode.name,
          label: mode.label,
          detail: mode.description,
          selected: mode == current,
        ),
    ]);

VideoDisplayMode? remoteDisplayChoice(String id) =>
    VideoDisplayMode.values.where((mode) => mode.name == id).firstOrNull;

/// La minuterie de veille, comme le menu la propose : le compte en épisodes
/// seulement devant un épisode ([episodes]).
RemoteSetting remoteSleepSetting(SleepTimer timer, {required bool episodes}) {
  final left = timer.episodesLeft;
  final remaining = timer.remaining;
  return RemoteSetting(key: RemoteSettingKey.sleep, choices: [
    RemoteTrack(
      id: _sleepOff,
      label: tr('Désactivée'),
      selected: !timer.isActive,
    ),
    if (episodes)
      for (final count in SleepTimer.episodeChoices)
        RemoteTrack(
          id: 'e$count',
          label: count == 1
              ? tr('À la fin de l’épisode')
              : tr('Après {0} épisodes', [count]),
          detail: timer.episodesChosen == count && left != null && left < count
              ? tr('reste {0}', [
                  tr('{0} épisode{1}', [left, left > 1 ? 's' : ''])
                ])
              : '',
          selected: timer.episodesChosen == count,
        ),
    for (final choice in SleepTimer.choices)
      RemoteTrack(
        id: 'm${choice.inMinutes}',
        label: _duration(choice),
        detail: timer.chosen == choice && remaining != null
            ? tr('reste {0}', [_duration(remaining)])
            : '',
        selected: timer.chosen == choice,
      ),
  ]);
}

/// Arrondi à la minute supérieure, comme le menu : jamais « 0 min ».
String _duration(Duration value) {
  final minutes = (value.inSeconds / 60).ceil();
  if (minutes < 60) return tr('{0} min', [minutes]);
  final rest = minutes % 60;
  return rest == 0
      ? tr('{0} h', [minutes ~/ 60])
      : '${minutes ~/ 60} h ${rest.toString().padLeft(2, '0')}';
}

/// Ce que la minuterie doit faire pour [id] : s'arrêter, compter des
/// épisodes, ou une durée. Null s'il ne désigne aucun choix proposé.
({int? episodes, Duration? duration})? remoteSleepChoice(
  String id, {
  required bool episodes,
}) {
  if (id == _sleepOff) return (episodes: null, duration: null);
  final value = int.tryParse(id.substring(1));
  if (value == null) return null;
  if (id.startsWith('e') && episodes) {
    return SleepTimer.episodeChoices.contains(value)
        ? (episodes: value, duration: null)
        : null;
  }
  if (id.startsWith('m')) {
    final duration = Duration(minutes: value);
    return SleepTimer.choices.contains(duration)
        ? (episodes: null, duration: duration)
        : null;
  }
  return null;
}
