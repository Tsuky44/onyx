import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../navigation/playback_launcher.dart';
import '../../screens/remote/remote_control_screen.dart';
import '../../services/remote_session.dart';
import 'remote_device_info.dart';

/// Branche [PlaybackLauncher] sur la télé que [session] pilote : tant qu'une
/// télé est connectée, une lecture demandée part sur elle.
void installTvPlayback(RemoteSession session) {
  PlaybackLauncher.elsewhere =
      (context, request) => playOnConnectedTv(context, session, request);
}

/// L'identifiant du titre de [media] (`Media` ou `HomeMediaItem`), nul pour
/// autre chose.
int? playbackMediaId(Object media) => switch (media) {
      HomeMediaItem(:final media) => media.id,
      Media(:final id) => id,
      _ => null,
    };

/// Lance [request] sur la télé de [session] ; faux pour la lire ici.
///
/// Une vidéo de l'appareil n'existe pas sur le serveur : elle se lit ici, avec
/// un mot pour le dire. Un envoi raté ne se rabat pas en silence sur le
/// téléphone : le message propose « Lire ici ».
Future<bool> playOnConnectedTv(
  BuildContext context,
  RemoteSession session,
  PlaybackRequest request,
) async {
  final device = session.device;
  final mediaId = playbackMediaId(request.media);
  if (device == null || mediaId == null) return false;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final name = remoteDeviceName(device);
  if (isDeviceVideoId(mediaId)) {
    messenger?.showSnackBar(SnackBar(
      content: Text(tr('Cette vidéo n’existe que sur cet appareil : elle '
          'se lit ici.')),
    ));
    return false;
  }
  try {
    await session.play(mediaId, resumeAtSeconds: request.resumeAtSeconds);
  } on RemoteSessionException catch (e) {
    messenger?.showSnackBar(SnackBar(
      content: Text(e.message),
      // Une action garde le message à l'écran jusqu'à ce qu'on la touche :
      // il couvrait la barre d'onglets, puis le mini-lecteur.
      persist: false,
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: tr('Lire ici'),
        onPressed: () => PlaybackLauncher.playHere(
          navigator,
          request.media,
          seasonNumber: request.seasonNumber,
          resumeAtSeconds: request.resumeAtSeconds,
        ),
      ),
    ));
    return true;
  }
  unawaited(HapticFeedback.lightImpact());
  final api = session.api;
  messenger?.showSnackBar(SnackBar(
    content: Text(tr('Lecture sur {0}', [name])),
    // Sans cela, l'action le garde à l'écran, par-dessus le mini-lecteur
    // qui mène déjà à la télécommande.
    persist: false,
    duration: const Duration(seconds: 4),
    action: api == null || !navigator.mounted
        ? null
        : SnackBarAction(
            label: tr('Télécommande'),
            onPressed: () => openRemoteControl(navigator,
                api: api, device: device, expectedMediaId: mediaId),
          ),
  ));
  return true;
}
