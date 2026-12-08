import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/media_subtitle_track.dart';
import '../../providers/auth_provider.dart';
import '../../services/cast/cast_playback.dart';
import '../../services/cast/cast_receiver.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../utils/poster_url.dart';
import '../../widgets/global/app_network_image.dart';
import '../../widgets/global/app_slider.dart';

/// Ouvre la télécommande de la diffusion en cours.
void openCastRemote(NavigatorState navigator) {
  unawaited(navigator.push(
    MaterialPageRoute<void>(builder: (_) => const CastRemoteScreen()),
  ));
}

/// La télécommande d'un téléviseur qui lit pour le téléphone (Chromecast,
/// AirPlay) : ce qu'il lit, pause, ±10 s, la barre de temps, la piste audio,
/// les sous-titres et l'arrêt. Voir [CastPlayback].
class CastRemoteScreen extends StatelessWidget {
  const CastRemoteScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CastPlayback?>(
      valueListenable: CastPlayback.current,
      builder: (context, playback, _) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          title: Text(playback?.receiver.deviceName ?? tr('Diffusion')),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: playback == null
                    ? const _Ended()
                    : ListenableBuilder(
                        listenable: playback,
                        builder: (context, _) => _Remote(playback: playback),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ended extends StatelessWidget {
  const _Ended();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Icon(AppIcons.cast, size: 44, color: AppColors.textMuted),
        const SizedBox(height: 16),
        Text(
          tr('La diffusion est terminée.'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary, height: 1.45),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: Text(tr('Fermer')),
        ),
      ],
    );
  }
}

class _Remote extends StatefulWidget {
  const _Remote({required this.playback});

  final CastPlayback playback;

  @override
  State<_Remote> createState() => _RemoteState();
}

class _RemoteState extends State<_Remote> {
  /// La seconde sous le doigt pendant un glissé ; la recherche part au
  /// relâchement, une par glissé et pas une par point.
  double? _dragging;

  CastPlayback get _playback => widget.playback;

  static String _clock(int seconds) {
    final d = Duration(seconds: seconds < 0 ? 0 : seconds);
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$minutes:$secs' : '$minutes:$secs';
  }

  void _commitDrag() {
    // Le curseur appelle `onChanged` au toucher : sa valeur est là quand le
    // doigt se lève, après le traitement de l'évènement.
    scheduleMicrotask(() {
      final value = _dragging;
      if (!mounted || value == null) return;
      setState(() => _dragging = null);
      unawaited(_playback.seekTo(value.round()));
    });
  }

  String? get _status => switch (_playback.phase) {
        CastPhase.loading => tr('Préparation sur le téléviseur…'),
        CastPhase.buffering => tr('Mise en mémoire tampon…'),
        CastPhase.failed =>
          tr('Le téléviseur n’arrive pas à lire ce flux. Vérifiez qu’il '
              'joint le serveur à la même adresse que ce téléphone.'),
        CastPhase.ended => tr('Lecture terminée.'),
        _ => null,
      };

  Future<void> _pickAudio() async {
    final tracks = _playback.audioTracks;
    final chosen = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      showDragHandle: true,
      builder: (context) => _Choices<int>(
        title: tr('Audio'),
        selected: _playback.audioIndex,
        choices: [
          for (var i = 0; i < tracks.length; i++) (i, tracks[i].displayName),
        ],
      ),
    );
    if (chosen != null) unawaited(_playback.chooseAudio(chosen));
  }

  Future<void> _pickSubtitle() async {
    final tracks = _playback.subtitleChoices;
    // -1 : aucun. Une valeur à part de « rien choisi », que rend la feuille
    // fermée d'un glissé.
    final chosen = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      showDragHandle: true,
      builder: (context) => _Choices<int>(
        title: tr('Sous-titres'),
        selected: _playback.subtitle == null
            ? -1
            : tracks.indexOf(_playback.subtitle!),
        choices: [
          (-1, tr('Aucun')),
          for (var i = 0; i < tracks.length; i++) (i, tracks[i].displayName),
        ],
      ),
    );
    if (chosen == null) return;
    final MediaSubtitleTrack? track = chosen < 0 ? null : tracks[chosen];
    unawaited(_playback.chooseSubtitle(track));
  }

  @override
  Widget build(BuildContext context) {
    final playback = _playback;
    final media = playback.media;
    final total = playback.duration.toDouble();
    final shown = _dragging ?? playback.position.toDouble();
    final playing = playback.phase == CastPhase.playing;
    final busy = playback.reopening || playback.phase == CastPhase.loading;
    final status = _status;
    final poster = cardPosterUrl(media.posterUrl,
        serverBaseUrl: context.read<AuthProvider>().apiClient.baseUrl);
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 200,
            height: 300,
            child: AppNetworkImage(
              url: poster,
              errorWidget: const ColoredBox(
                color: AppColors.surfaceElevated,
                child:
                    Icon(AppIcons.movie, size: 44, color: AppColors.textMuted),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          media.title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: AppType.title3, fontWeight: FontWeight.w700),
        ),
        if (media.subtitle != null) ...[
          const SizedBox(height: 4),
          Text(media.subtitle!,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textSecondary)),
        ],
        const SizedBox(height: 8),
        // Toujours la même hauteur : un message qui vient ne pousse pas les
        // boutons sous le doigt.
        SizedBox(
          height: 44,
          child: Center(
            child: status == null
                ? null
                : Semantics(
                    liveRegion: true,
                    child: Text(status,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppType.subhead)),
                  ),
          ),
        ),
        Listener(
          onPointerUp: (_) => _commitDrag(),
          onPointerCancel: (_) => setState(() => _dragging = null),
          child: AppSlider(
            value: total > 0 ? shown.clamp(0.0, total).toDouble() : 0,
            max: total > 0 ? total : 1,
            semanticLabel: tr('Position de lecture'),
            label: _clock(shown.round()),
            onChanged: total > 0 ? (v) => setState(() => _dragging = v) : null,
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_clock(shown.round())),
            Text(_clock(playback.duration),
                style: const TextStyle(color: AppColors.textSecondary)),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              iconSize: 36,
              tooltip: tr('Reculer de 10 secondes'),
              icon: const Icon(Icons.replay_10_rounded),
              onPressed: busy ? null : () => unawaited(playback.seekBy(-10)),
            ),
            const SizedBox(width: 20),
            IconButton.filled(
              iconSize: 40,
              tooltip: playing ? tr('Pause') : tr('Lecture'),
              icon: busy
                  ? const SizedBox.square(
                      dimension: 40,
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                    )
                  : Icon(playing ? AppIcons.pause : AppIcons.play),
              onPressed: busy ? null : () => unawaited(playback.togglePlay()),
            ),
            const SizedBox(width: 20),
            IconButton(
              iconSize: 36,
              tooltip: tr('Avancer de 10 secondes'),
              icon: const Icon(Icons.forward_10_rounded),
              onPressed: busy ? null : () => unawaited(playback.seekBy(10)),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            if (playback.audioTracks.length > 1)
              OutlinedButton.icon(
                onPressed: busy ? null : _pickAudio,
                icon: const Icon(Icons.volume_up_rounded),
                label: Text(tr('Audio')),
              ),
            if (playback.subtitleChoices.isNotEmpty)
              OutlinedButton.icon(
                onPressed: busy ? null : _pickSubtitle,
                icon: const Icon(AppIcons.subtitles),
                label: Text(tr('Sous-titres')),
              ),
          ],
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () => unawaited(playback.stop()),
          icon: const Icon(AppIcons.stop),
          label: Text(tr('Arrêter la diffusion')),
        ),
      ],
    );
  }
}

/// Une liste à un choix dans une feuille du bas : les pistes audio, les
/// sous-titres.
class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.title,
    required this.selected,
    required this.choices,
  });

  final String title;
  final T selected;
  final List<(T, String)> choices;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(title,
                style: const TextStyle(
                    fontSize: AppType.title3, fontWeight: FontWeight.w700)),
          ),
          for (final (value, label) in choices)
            ListTile(
              title: Text(label),
              selected: value == selected,
              trailing:
                  value == selected ? const Icon(AppIcons.check) : null,
              onTap: () => Navigator.of(context).pop(value),
            ),
        ],
      ),
    );
  }
}
