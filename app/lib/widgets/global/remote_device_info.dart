import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../theme/app_icons.dart';

/// L'icône d'un appareil, d'après la plateforme qu'il annonce.
IconData remoteDeviceIcon(RemoteDevice device) {
  final client = device.client;
  if (client.startsWith('Android TV') || client.startsWith('tvOS')) {
    return AppIcons.television;
  }
  if (client.startsWith('Android') || client.startsWith('iOS')) {
    return AppIcons.phone;
  }
  // Le web est aussi la page qu'ouvre un téléviseur LG (ADR-0076).
  if (client.startsWith('Web')) {
    final name = device.name.toLowerCase();
    return name.contains('lg') || name.contains('webos')
        ? AppIcons.television
        : AppIcons.computer;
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
