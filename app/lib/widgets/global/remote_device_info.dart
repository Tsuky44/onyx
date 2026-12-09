import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../models/remote_state.dart';
import '../../theme/app_icons.dart';

/// L'appareil est une télé, d'après la plateforme qu'il annonce : son icône
/// le dit. Tout appareil du compte se pilote, télé ou non.
bool remoteDeviceIsTv(RemoteDevice device) {
  final client = device.client;
  if (client.startsWith('Android TV') ||
      client.startsWith('tvOS') ||
      client.startsWith('webOS') ||
      client.startsWith('Tizen')) {
    return true;
  }
  // Un téléviseur LG ou Samsung d'avant l'étiquette dédiée s'annonçait comme
  // le web : seul son nom pouvait le trahir.
  if (client.startsWith('Web')) {
    final name = device.name.toLowerCase();
    return name.contains('lg') ||
        name.contains('webos') ||
        name.contains('samsung') ||
        name.contains('tizen');
  }
  return false;
}

/// L'icône d'un appareil, d'après la plateforme qu'il annonce.
IconData remoteDeviceIcon(RemoteDevice device) {
  if (remoteDeviceIsTv(device)) return AppIcons.television;
  final client = device.client;
  if (client.startsWith('Android') || client.startsWith('iOS')) {
    return AppIcons.phone;
  }
  return AppIcons.computer;
}

/// Le nom à montrer : celui de l'appareil, sinon sa plateforme.
String remoteDeviceName(RemoteDevice device) => device.name.isNotEmpty
    ? device.name
    : (device.client.isNotEmpty ? device.client : tr('Appareil sans nom'));

/// Le titre lu, avec l'épisode d'une série.
String remotePlayingTitle(RemotePlaying playing) => playing.showTitle.isEmpty
    ? playing.title
    : tr('{0} · {1}', [playing.showTitle, playing.subtitle]);

/// La ligne principale d'un titre lu par une télé : la série, ou le film.
String remoteMediaHeadline(RemoteMediaInfo media) =>
    media.showTitle.isEmpty ? media.title : media.showTitle;

/// La ligne d'en dessous pour un épisode : « S1 · É2 · Son titre ». Nulle
/// pour un film.
String? remoteMediaDetail(RemoteMediaInfo media) {
  if (media.showTitle.isEmpty) return null;
  if (media.episode <= 0) return media.title;
  final code = media.season > 0
      ? tr('S{0} · É{1}', [media.season, media.episode])
      : tr('É{0}', [media.episode]);
  return media.title.isEmpty ? code : tr('{0} · {1}', [code, media.title]);
}
