import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../navigation/playback_launcher.dart';

/// Ouvre le lecteur pour un média envoyé depuis un autre appareil du compte,
/// quel que soit l'écran affiché.
void Function(HomeMediaItem media, Duration? position) remoteControlOpener(
  GlobalKey<NavigatorState> navigatorKey,
) {
  return (media, position) {
    final navigator = navigatorKey.currentState;
    // Ici quoi qu'il arrive : c'est l'ordre d'une télécommande qui arrive sur
    // cet appareil, il ne repart pas ailleurs.
    if (navigator != null) {
      unawaited(PlaybackLauncher.playHere(navigator, media,
          resumeAtSeconds: position?.inSeconds));
    }
  };
}
