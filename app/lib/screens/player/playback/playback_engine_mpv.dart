import 'package:flutter/painting.dart' show BoxFit;

import '../../../utils/app_platform.dart';
import 'aether_playback_session.dart';
import 'engine_standby.dart';
import 'exo_playback_session.dart';
import 'exo_standby.dart';
import 'mpv_playback_session.dart';
import 'mpv_standby.dart';
import 'playback_session.dart';
import 'tizen_playback_session.dart';
import 'webos_playback_session.dart';

/// Construit la session pour cette plateforme.
///
/// Chaque implémentation gère le cycle de vie de son propre moteur — mpv prend
/// et rend une instance mise en commun, ExoPlayer crée et détruit la sienne.
/// Le contrôleur n'a donc rien à savoir de l'un ni de l'autre.
PlaybackSession createPlaybackSession() {
  if (AppPlatform.isAndroid) return ExoPlaybackSession();
  // AetherEngine sur tous les appareils Apple, en Direct Play : voir
  // l'ADR-0038.
  if (AppPlatform.isApple) return AetherPlaybackSession();
  // Un téléviseur LG lit le fichier par son propre pipeline : voir
  // l'ADR-0076. Un téléviseur Samsung Tizen passe par webapis.avplay.
  if (AppPlatform.isWebOS) return createWebOSPlaybackSession();
  if (AppPlatform.isTizen) return createTizenPlaybackSession();
  return MpvPlaybackSession();
}

/// Ce que le moteur d'ici peut avancer du média suivant, ou null.
///
/// Rien sur un téléviseur LG ou Samsung, dont l'unique décodeur est pris par
/// le film en cours, ni sur un appareil Apple, où un second AetherEngine n'a
/// pas été essayé : le ticket et les pistes y sont quand même prêts d'avance.
EngineStandby? createEngineStandby() {
  if (AppPlatform.isAndroid) return ExoStandby();
  if (AppPlatform.isApple || AppPlatform.isWeb) return null;
  return MpvStandby();
}

/// Si le moteur d'ici ouvre le fichier lui-même (Direct Play).
///
/// Un onglet de bureau ne lit pas les conteneurs et les codecs d'une
/// médiathèque privée : le web part directement en HLS, au palier que la liste
/// de pistes indique. Tous les moteurs natifs ouvrent le fichier — AetherEngine
/// compris (ADR-0038) — et le navigateur d'un téléviseur LG aussi, dont le
/// `<video>` confie le fichier aux décodeurs du téléviseur (ADR-0076).
bool get engineOpensFiles => !AppPlatform.isWeb || AppPlatform.isWebTv;

/// Si le moteur d'ici voit les sous-titres du fichier.
///
/// Un `<video>` ne connaît que les `<track>` qu'on lui donne : dans un
/// navigateur — Direct Play d'un téléviseur LG compris — les sous-titres
/// viennent toujours des WebVTT du serveur.
bool get engineReadsEmbeddedSubtitles => !AppPlatform.isWeb;

/// Si le moteur d'ici change de piste audio dans une session HLS sans la
/// rouvrir.
///
/// Pas AetherEngine : il confie une session HLS à `AVPlayer` (route
/// `remoteBypass`), qui garde le choix de la rendition audio et ignore
/// `selectAudioTrack` (« AVPlayer owns the audio selection on the remote-HLS
/// bypass »). Changer de langue y rouvre la session avec la piste demandée.
bool get engineSwitchesHlsAudio => !AppPlatform.isApple;

/// Si le moteur d'ici cadre la zone utile de l'image, sans ses bandes
/// incrustées (`activeArea`, ADR-0067).
///
/// Seul mpv le fait, dans une fenêtre comme dans un navigateur : ExoPlayer,
/// AetherEngine et le `<video>` d'un téléviseur LG cadrent le fichier entier.
/// À lire pour savoir où tombe l'image à l'écran, avec
/// `NativeVideoFraming.pictureRect`.
bool get engineFramesActiveArea =>
    !AppPlatform.isAndroid && !AppPlatform.isApple && !AppPlatform.isWebTv;

/// Le cadrage que le moteur d'ici applique vraiment quand on lui demande
/// [fit] : les téléviseurs web (LG webOS et Samsung Tizen) ne remplissent pas
/// la hauteur en conservant le recadrage, et gardent l'image entière.
BoxFit engineVideoFit(BoxFit fit) =>
    AppPlatform.isWebTv && fit == BoxFit.fitHeight ? BoxFit.contain : fit;
