import 'package:material_ui/material_ui.dart';

import '../../../services/api_client.dart';
import '../../../services/cast/cast_playback.dart';
import '../../../services/cast/cast_support.dart';
import '../../../widgets/global/cast_sheet.dart';
import '../../cast/cast_remote_screen.dart';

/// « Diffuser » depuis le lecteur : le choix du téléviseur, puis la
/// télécommande. Le lecteur ne sait rien de Cast ni d'AirPlay : il donne ce
/// qu'il joue et où il en est, et apprend seulement si le téléviseur a pris
/// le relais.
abstract final class PlayerCast {
  static bool offered(int mediaId) => CastSupport.canCast(mediaId);

  /// Ouvre « Diffuser sur… ». Rend true quand un téléviseur lit le média :
  /// le lecteur n'a alors plus qu'à se fermer.
  ///
  /// [position] est lu au moment du choix, pas à l'ouverture de la feuille :
  /// le film continue derrière elle. [onStarting] part quand l'écran est
  /// choisi : le lecteur se met en pause pendant que le téléviseur démarre.
  static Future<bool> pick(
    BuildContext context, {
    required ApiClient api,
    required int id,
    required String title,
    required String showTitle,
    required String posterUrl,
    required Duration duration,
    required Duration Function() position,
    required int audioIndex,
    required String? subtitleLang,
    required VoidCallback onStarting,
  }) async {
    final episode = showTitle.isNotEmpty;
    final started = await showCastSheet(
      context,
      api: api,
      media: CastMedia(
        id: id,
        title: episode ? showTitle : title,
        subtitle: episode ? title : null,
        posterUrl: posterUrl.isEmpty ? null : posterUrl,
        durationSeconds: duration.inSeconds,
      ),
      startSeconds: () => position().inSeconds,
      audioIndex: audioIndex,
      subtitleLang: subtitleLang,
      onStarting: onStarting,
    );
    return started != null;
  }

  static void openRemote(NavigatorState navigator) =>
      openCastRemote(navigator);
}
