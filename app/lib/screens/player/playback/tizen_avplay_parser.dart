/// Analyse et traduction pures des réponses de `webapis.avplay` (Samsung Tizen).
///
/// Extraites de `tizen_playback_session_web.dart` pour rester testables sur VM
/// sans navigateur ni téléviseur : décodage des pistes `getTotalTrackInfo()`,
/// paramètres vidéo, choix de la langue préférée, mode d'affichage et
/// classification des codes d'erreur AVPlay.
library;

import 'dart:convert';

import 'package:flutter/painting.dart' show BoxFit;

import 'playback_session.dart';

/// Pistes audio extraites du tableau brut retourné par `getTotalTrackInfo()`.
///
/// Chaque entrée AVPlay porte un `type` (`'VIDEO'`, `'AUDIO'`, `'TEXT'`), un
/// `index` entier passé tel quel à `setSelectTrack('AUDIO', index)` et un
/// `extra_info` sérialisé en chaîne JSON.
List<PlaybackTrack> parseAvPlayAudioTracks(
  List<Map<String, Object?>> rawTracks,
) {
  final tracks = <PlaybackTrack>[];
  for (final entry in rawTracks) {
    final type = entry['type']?.toString().toUpperCase();
    if (type != 'AUDIO') continue;
    final index = _parseInt(entry['index']);
    if (index == null) continue;
    final info = _decodeExtraInfo(entry['extra_info']);
    final language = _firstNonEmpty(info, const ['language', 'lang']);
    final title = _firstNonEmpty(info, const ['title', 'name', 'label']);
    tracks.add(PlaybackTrack(
      id: '$index',
      language: language,
      title: title,
    ));
  }
  return tracks;
}

/// Si AVPlay a démarré ailleurs qu'au point de reprise [target] donné avant la
/// préparation.
///
/// La documentation de Samsung l'autorise dans l'état `IDLE`, celle de ses
/// écrans professionnels non : un téléviseur qui l'ignore part du début du
/// film. La marge laisse à AVPlay l'image clé qui précède le point.
bool avPlayMissedStart({
  required Duration target,
  required Duration position,
}) =>
    (target - position).abs() > const Duration(seconds: 15);

/// Dimensions vidéo extraites de l'entrée `VIDEO` de `getTotalTrackInfo()`.
PlaybackVideoParams parseAvPlayVideoParams(
  List<Map<String, Object?>> rawTracks,
) {
  for (final entry in rawTracks) {
    final type = entry['type']?.toString().toUpperCase();
    if (type != 'VIDEO') continue;
    final info = _decodeExtraInfo(entry['extra_info']);
    final width = _parseInt(info['Width'] ?? info['width']);
    final height = _parseInt(info['Height'] ?? info['height']);
    if (width != null && height != null && width > 0 && height > 0) {
      return PlaybackVideoParams(
        width: width,
        height: height,
        aspect: width / height,
      );
    }
  }
  return PlaybackVideoParams.unknown;
}

/// Première piste audio qui correspond aux langues préférées de l'utilisateur.
PlaybackTrack? pickPreferredAvPlayAudioTrack(
  List<PlaybackTrack> tracks,
  List<String> preferredLanguages,
) {
  if (tracks.isEmpty || preferredLanguages.isEmpty) return null;
  for (final wanted in preferredLanguages) {
    final normalized = wanted.trim().toLowerCase();
    if (normalized.isEmpty) continue;
    for (final track in tracks) {
      final lang = track.language?.trim().toLowerCase() ?? '';
      if (lang == normalized) return track;
    }
  }
  return null;
}

/// Mode d'affichage AVPlay correspondant au [BoxFit] demandé par le lecteur.
String avPlayDisplayMethod(BoxFit fit) => switch (fit) {
      BoxFit.cover || BoxFit.fill => 'PLAYER_DISPLAY_MODE_FULL_SCREEN',
      _ => 'PLAYER_DISPLAY_MODE_LETTER_BOX',
    };

/// Classe un code d'erreur `onerror` de `webapis.avplay`.
///
/// Un conteneur ou codec refusé par le décodeur matériel Samsung devient
/// [PlaybackFailureKind.unsupported], que le contrôleur rattrape en basculant
/// sur le repli HLS. Une coupure réseau ou HTTP reste une panne de source
/// affichée clairement à l'écran (exigence QA Samsung).
PlaybackFailureKind classifyAvPlayError(String errorCode) {
  final code = errorCode.trim().toUpperCase();
  if (code.contains('NOT_SUPPORTED') ||
      code.contains('UNSUPPORTED') ||
      code.contains('INVALID_PARAMETER') ||
      code.contains('DECODER')) {
    return PlaybackFailureKind.unsupported;
  }
  if (code.contains('CONNECTION') ||
      code.contains('NETWORK') ||
      code.contains('HTTP') ||
      code.contains('TIMEOUT') ||
      code.contains('INVALID_URI')) {
    return PlaybackFailureKind.source;
  }
  return PlaybackFailureKind.unknown;
}

Map<String, Object?> _decodeExtraInfo(Object? raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  if (raw is String && raw.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {
      // Un extra_info tronqué ou non JSON ne doit pas empêcher la lecture.
    }
  }
  return const {};
}

int? _parseInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

String? _firstNonEmpty(Map<String, Object?> map, List<String> keys) {
  for (final key in keys) {
    final value = map[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}
