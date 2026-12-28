import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../navigation/playback_launcher.dart';
import '../../providers/auth_provider.dart';
import '../../screens/cast/cast_remote_screen.dart';
import '../../services/api_client.dart';
import '../../services/cast/cast_playback.dart';
import '../../services/cast/cast_receiver.dart';
import '../../services/cast/cast_support.dart';
import '../../services/notices/notices.dart';
import '../../utils/screen_time_refusal.dart';

/// Ce que la télécommande dira de [media] (`Media` ou `HomeMediaItem`), nul
/// pour ce qui ne se lit pas tel quel (une série, une saison).
CastMedia? castMediaOf(Object media) {
  final item = media is HomeMediaItem ? media : null;
  final played = item?.media ?? (media is Media ? media : null);
  if (played == null) return null;
  if (played.type != MediaType.movie && played.type != MediaType.episode) {
    return null;
  }
  final show = item?.showTitle ?? '';
  final episode = played.type == MediaType.episode && show.isNotEmpty;
  return CastMedia(
    id: played.id,
    title: episode ? show : played.title,
    subtitle: episode ? item?.episodeTitle ?? played.title : null,
    posterUrl: item?.displayPosterUrl ?? played.posterUrl,
    durationSeconds: item?.effectiveDuration ?? played.duration,
  );
}

/// Lance [request] sur le téléviseur d'une diffusion en cours ; faux quand rien
/// ne se diffuse, ou que ce titre ne se diffuse pas.
///
/// L'écran choisi le reste tant que la diffusion n'est pas arrêtée : le film
/// suivant y part par le bouton « Lecture » de sa fiche, sans repasser par
/// « Diffuser sur… ». Un échec ne se rabat pas en silence sur le téléphone : le
/// message propose « Lire ici », comme pour un appareil piloté.
Future<bool> playOnCastingTv(
    BuildContext context, PlaybackRequest request) async {
  final running = CastPlayback.current.value;
  final media = castMediaOf(request.media);
  if (running == null || media == null || !CastSupport.canCast(media.id)) {
    return false;
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  final reading =
      running.phase != CastPhase.ended && running.phase != CastPhase.failed;
  if (reading &&
      running.media.id == media.id &&
      request.resumeAtSeconds == null) {
    openCastRemote(navigator);
    return true;
  }
  final api = context.read<AuthProvider>().apiClient;
  final name = running.receiver.deviceName;
  // La télécommande s'ouvre tout de suite : elle dit que le téléviseur se
  // prépare, au lieu d'un bouton qui semble n'avoir rien fait.
  final starting = _startNext(running, media, api, request);
  openCastRemote(navigator);
  try {
    await starting;
  } catch (error) {
    debugPrint('playOnCastingTv: ${media.id}: $error');
    Notices.confirm(
      screenTimeRefusal(error) ??
          tr('La lecture sur {0} n’a pas démarré.', [name]),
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
  }
  return true;
}

Future<void> _startNext(CastPlayback running, CastMedia media, ApiClient api,
    PlaybackRequest request) async {
  final at = request.resumeAtSeconds ?? await _resumeOf(api, request.media);
  await running.replace(media, startSeconds: at);
}

/// Là où en est le compte ; ce que la fiche en savait si le serveur ne répond
/// pas.
Future<int> _resumeOf(ApiClient api, Object media) async {
  final item = media is HomeMediaItem ? media : null;
  final id = item?.media.id ?? (media as Media).id;
  try {
    final progress = await api.getProgress(id);
    if (progress['is_finished'] as bool? ?? false) return 0;
    return progress['current_position_seconds'] as int? ?? 0;
  } catch (error) {
    debugPrint('playOnCastingTv: progress of $id: $error');
    return item == null || item.isFinished ? 0 : item.currentPositionSeconds;
  }
}
