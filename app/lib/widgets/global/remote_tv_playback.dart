import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../navigation/playback_launcher.dart';
import '../../screens/remote/remote_control_screen.dart';
import '../../services/notices/notices.dart';
import '../../services/remote_session.dart';
import 'cast_launch.dart';
import 'child_title_offer.dart';
import 'remote_device_info.dart';

/// Branche [PlaybackLauncher] sur la télé que [session] pilote : tant qu'une
/// télé est connectée, une lecture demandée part sur elle. Une diffusion en
/// cours (Chromecast, AirPlay) passe d'abord : c'est elle que l'on regarde.
void installTvPlayback(RemoteSession session) {
  PlaybackLauncher.elsewhere = (context, request) async {
    if (await playOnCastingTv(context, request)) return true;
    if (!context.mounted) return false;
    return playOnConnectedTv(context, session, request);
  };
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
  final navigator = Navigator.of(context, rootNavigator: true);
  final name = remoteDeviceName(device);
  if (isDeviceVideoId(mediaId)) {
    Notices.confirm(tr('Cette vidéo n’existe que sur cet appareil : elle '
        'se lit ici.'));
    return false;
  }
  Future<void> send() =>
      session.play(mediaId, resumeAtSeconds: request.resumeAtSeconds);
  try {
    try {
      await send();
    } on RemoteTitleHiddenException catch (e) {
      final api = session.api;
      if (api == null || !navigator.mounted) return true;
      final added = await offerTitleToChild(navigator.context,
          api: api, child: e.child, mediaId: mediaId);
      if (!added) return true;
      await send();
    }
  } on RemoteSessionException catch (e) {
    Notices.confirm(
      e.message,
      error: true,
      duration: const Duration(seconds: 6),
      actionLabel: tr('Lire ici'),
      onAction: () => PlaybackLauncher.playHere(
        navigator,
        request.media,
        seasonNumber: request.seasonNumber,
        resumeAtSeconds: request.resumeAtSeconds,
      ),
    );
    return true;
  }
  unawaited(HapticFeedback.lightImpact());
  final api = session.api;
  final remote = api == null || !navigator.mounted
      ? null
      : () => openRemoteControl(navigator,
          api: api, device: device, expectedMediaId: mediaId);
  Notices.confirm(
    tr('Lecture sur {0}', [name]),
    duration: const Duration(seconds: 4),
    actionLabel: remote == null ? null : tr('Télécommande'),
    onAction: remote,
  );
  return true;
}
