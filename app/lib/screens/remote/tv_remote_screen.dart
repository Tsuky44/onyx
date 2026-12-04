import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../models/remote_control.dart';
import '../../models/remote_state.dart';
import '../../navigation/detail_flight.dart';
import '../../navigation/playback_launcher.dart';
import '../../navigation/shell_navigator.dart';
import '../../services/remote_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../utils/format.dart';
import '../../utils/on_screen.dart';
import '../../utils/poster_url.dart';
import '../../widgets/global/app_network_image.dart';
import '../../widgets/global/app_slider.dart';
import '../../widgets/global/glass_chrome.dart';
import '../../widgets/global/remote_device_info.dart';
import 'tv_remote_panels.dart';

/// Le nom de route de la télécommande : on ne l'empile pas deux fois.
const String tvRemoteRouteName = '/tv-remote';

/// Ouvre la télécommande de la télé pilotée. [expectedMediaId] : le titre
/// qu'on vient d'y lancer, attendu tant qu'il n'a pas démarré.
Future<void> openTvRemote(
  NavigatorState navigator, {
  required RemoteSession session,
  int? expectedMediaId,
}) {
  var onTop = false;
  navigator.popUntil((route) {
    onTop = route.settings.name == tvRemoteRouteName;
    return true;
  });
  if (onTop) return Future.value();
  return navigator.push(MaterialPageRoute<void>(
    settings: const RouteSettings(name: tvRemoteRouteName),
    fullscreenDialog: true,
    builder: (_) =>
        TvRemoteScreen(session: session, expectedMediaId: expectedMediaId),
  ));
}

/// La télécommande plein écran de la télé pilotée
/// (docs/telecommande-telephone.md, 5.5) : ce qu'elle lit, la barre de
/// temps, ±10 s, lecture/pause, « Passer l'intro », les épisodes, les
/// pistes, les questions du lecteur, la fiche, la reprise ici et l'arrêt.
///
/// Tout passe par [RemoteSession] : l'état suivi en continu, les ordres
/// montrés avant confirmation. Fermer l'écran ne touche pas à la lecture.
class TvRemoteScreen extends StatefulWidget {
  const TvRemoteScreen({
    super.key,
    required this.session,
    this.expectedMediaId,
  });

  final RemoteSession session;
  final int? expectedMediaId;

  /// Au-delà, le titre envoyé n'a pas démarré.
  static const Duration launchLimit = Duration(seconds: 25);

  @override
  State<TvRemoteScreen> createState() => _TvRemoteScreenState();
}

class _TvRemoteScreenState extends State<TvRemoteScreen>
    with OnScreenState<TvRemoteScreen> {
  RemoteSession get _session => widget.session;

  /// Un tic par seconde pour la barre et les comptes à rebours.
  Timer? _tick;
  final Stopwatch _opened = Stopwatch()..start();
  late bool _awaiting = widget.expectedMediaId != null;
  double? _dragging;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
  }

  @override
  void didChangeOnScreen(bool onScreen) {
    _tick?.cancel();
    _tick = null;
    if (!onScreen) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_awaiting && _opened.elapsed >= TvRemoteScreen.launchLimit) {
        _awaiting = false;
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _session.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (_awaiting && _session.state?.media?.id == widget.expectedMediaId) {
      _awaiting = false;
    }
    setState(() {});
  }

  void _say(String message) => ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(SnackBar(content: Text(message)));

  /// Un ordre, avec un léger retour haptique. Faux s'il n'est pas parti.
  Future<bool> _send(
    RemoteAction action, {
    Duration position = Duration.zero,
    Duration delta = Duration.zero,
    String track = '',
    RemotePrompt? prompt,
    bool accept = false,
  }) async {
    unawaited(HapticFeedback.selectionClick());
    try {
      await _session.send(action,
          position: position,
          delta: delta,
          track: track,
          prompt: prompt,
          accept: accept);
      return true;
    } on RemoteSessionException catch (e) {
      if (mounted) _say(e.message);
      return false;
    }
  }

  Future<void> _stop() async {
    if (await _send(RemoteAction.stop) && mounted) {
      Navigator.of(context).pop();
    }
  }

  /// « Voir la fiche » : celle du film, ou de la série d'un épisode (le
  /// serveur remonte de l'un à l'autre). Ce qu'on y lance part sur la télé.
  Future<void> _openDetails(RemoteMediaInfo info) async {
    final api = _session.api;
    if (api == null || _busy) return;
    setState(() => _busy = true);
    try {
      final details = await api.getMediaDetails(info.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      final target = shellNavigatorKey.currentContext;
      if (target == null || !target.mounted) return;
      await openMediaDetail(
        target,
        Media(
          id: details.id,
          type: details.type,
          title: details.title,
          duration: details.duration,
          posterUrl: details.posterUrl,
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        measureCard: false,
      );
    } catch (e) {
      debugPrint('TvRemote: fiche ${info.id}: $e');
      if (mounted) _say(tr('Impossible d’ouvrir la fiche.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// « Reprendre ici » : la télé s'arrête et ce téléphone reprend à la même
  /// seconde. Le titre complet vient de ce que le serveur sait des lectures
  /// du compte, comme pour l'avis « Lecture sur un autre appareil ».
  Future<void> _resumeHere(RemotePlayerState state) async {
    final info = state.media;
    final api = _session.api;
    if (info == null || api == null || _busy) return;
    setState(() => _busy = true);
    final at = _session.position;
    Object item = Media(
      id: info.id,
      type: info.showTitle.isEmpty ? MediaType.movie : MediaType.episode,
      title: info.title,
      duration: state.duration.inSeconds,
      posterUrl: info.posterUrl,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
    try {
      final plays = await api.getMyRemotePlaybacks();
      final match =
          plays.where((p) => p.session.mediaId == info.id).firstOrNull;
      if (match != null) item = match.media;
    } catch (e) {
      // Serveur plus ancien ou réseau lent : le titre seul suffit au lecteur,
      // qui charge le reste lui-même.
      debugPrint('TvRemote: lectures du compte: $e');
    }
    try {
      await _session.send(RemoteAction.stop);
    } on RemoteSessionException catch (e) {
      // La télé ne répond plus : la lecture reprend ici quand même, c'est ce
      // qui est demandé.
      debugPrint('TvRemote: arrêt avant reprise: $e');
    }
    if (!mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.pop();
    unawaited(PlaybackLauncher.playHere(navigator, item,
        resumeAtSeconds: at.inSeconds));
  }

  static String _clock(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final minutes = two(d.inMinutes.remainder(60));
    final seconds = two(d.inSeconds.remainder(60));
    return d.inHours > 0
        ? '${d.inHours}:$minutes:$seconds'
        : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final device = _session.device;
    final name = device == null ? '' : remoteDeviceName(device);
    final media = _session.state?.media;
    final poster = media == null
        ? null
        : cardPosterUrl(media.posterUrl, serverBaseUrl: _session.api?.baseUrl);
    return Scaffold(
      backgroundColor: AppColors.background,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          tooltip: tr('Fermer'),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        centerTitle: true,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(device == null ? AppIcons.devices : remoteDeviceIcon(device),
                size: 18, color: AppColors.accent),
            const SizedBox(width: 8),
            Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
      body: Stack(
        children: [
          if (poster != null && glassBlurs(context))
            Positioned.fill(child: _Backdrop(url: poster)),
          SafeArea(
            child: GestureDetector(
              // Glisser vers le bas ferme, comme une feuille.
              onVerticalDragEnd: (details) {
                if ((details.primaryVelocity ?? 0) > 300) {
                  Navigator.of(context).maybePop();
                }
              },
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: _body(name),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(String text, {bool busy = false}) => Column(
        children: [
          if (busy)
            const CircularProgressIndicator(strokeWidth: 2.5)
          else
            const Icon(AppIcons.devices, size: 44, color: AppColors.textMuted),
          const SizedBox(height: 16),
          Text(
            text,
            textAlign: TextAlign.center,
            style:
                const TextStyle(color: AppColors.textSecondary, height: 1.45),
          ),
        ],
      );

  Widget _body(String name) {
    if (!_session.isConnected) return _message(tr('Aucun appareil connecté.'));
    if (_session.otherProfile) {
      return _message(tr(
          '{0} affiche un autre profil. Lancez un titre pour la reprendre.',
          [name]));
    }
    if (!_session.reachable) {
      return _message(tr('Onyx n’est plus ouvert sur {0}.', [name]));
    }
    final state = _session.state;
    final media = state?.media;
    if (_awaiting) {
      return _message(tr('Lancement sur {0}…', [name]), busy: true);
    }
    if (state == null ||
        media == null ||
        state.playback == RemotePlayerPhase.idle) {
      return _message(widget.expectedMediaId != null &&
              _opened.elapsed >= TvRemoteScreen.launchLimit
          ? tr(
              'La lecture n’a pas démarré. Vérifiez qu’Onyx est '
              'ouvert sur {0}.',
              [name])
          : tr('Rien n’est en lecture sur {0}.', [name]));
    }
    return _playing(state, media);
  }

  Widget _playing(RemotePlayerState state, RemoteMediaInfo media) {
    final position = _session.position;
    final total = state.duration.inSeconds.toDouble();
    final shown = _dragging ?? position.inSeconds.toDouble();
    final paused = state.playback == RemotePlayerPhase.paused;
    final starting = state.playback == RemotePlayerPhase.starting;
    final detail = remoteMediaDetail(media);
    final remaining = (state.duration - position).inSeconds;
    final prompt = state.prompt;
    return Column(
      children: [
        DecoratedBox(
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(12)),
            boxShadow: [
              BoxShadow(
                  color: Color(0x80000000),
                  blurRadius: 30,
                  offset: Offset(0, 12)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 172,
              height: 258,
              child: AppNetworkImage(
                url: cardPosterUrl(media.posterUrl,
                    serverBaseUrl: _session.api?.baseUrl),
                errorWidget: const ColoredBox(
                  color: AppColors.surfaceElevated,
                  child: Icon(AppIcons.movie,
                      size: 44, color: AppColors.textMuted),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          remoteMediaHeadline(media),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: AppType.title3, fontWeight: FontWeight.w700),
        ),
        if (detail != null) ...[
          const SizedBox(height: 4),
          Text(detail,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textSecondary)),
        ],
        if (prompt != null) ...[
          const SizedBox(height: 16),
          TvRemotePromptCard(
            key: ValueKey(prompt),
            prompt: prompt,
            seconds: state.promptSeconds,
            nextTitle: state.nextEpisode?.title,
            onAnswer: (accept) => unawaited(
                _send(RemoteAction.answer, prompt: prompt, accept: accept)),
          ),
        ],
        const SizedBox(height: 16),
        // La recherche part au relâchement : une par glissé, pas une par point.
        Listener(
          onPointerUp: (_) => _commitDrag(),
          onPointerCancel: (_) => setState(() => _dragging = null),
          child: AppSlider(
            value: total > 0 ? shown.clamp(0, total) : 0,
            max: total > 0 ? total : 1,
            semanticLabel: tr('Position de lecture'),
            label: _clock(Duration(seconds: shown.round())),
            onChanged: total > 0 ? (v) => setState(() => _dragging = v) : null,
          ),
        ),
        Row(
          children: [
            Text(_clock(Duration(seconds: shown.round()))),
            Expanded(
              child: Text(
                total > 0 ? tr('Fin à {0}', [formatEndClock(remaining)]) : '',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: AppColors.textMuted, fontSize: AppType.caption),
              ),
            ),
            Text(_clock(state.duration),
                style: const TextStyle(color: AppColors.textSecondary)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              iconSize: 30,
              tooltip: tr('Épisode précédent'),
              icon: const Icon(Icons.skip_previous_rounded),
              onPressed: state.previousEpisode == null
                  ? null
                  : () => unawaited(_send(RemoteAction.previousEpisode)),
            ),
            IconButton(
              iconSize: 34,
              tooltip: tr('Reculer de 10 secondes'),
              icon: const Icon(Icons.replay_10_rounded),
              onPressed: () => unawaited(_send(RemoteAction.seekBy,
                  delta: const Duration(seconds: -10))),
            ),
            IconButton.filled(
              iconSize: 40,
              tooltip: paused ? tr('Lecture') : tr('Pause'),
              icon: Icon(paused ? AppIcons.play : AppIcons.pause),
              onPressed: starting
                  ? null
                  : () => unawaited(
                      _send(paused ? RemoteAction.resume : RemoteAction.pause)),
            ),
            IconButton(
              iconSize: 34,
              tooltip: tr('Avancer de 10 secondes'),
              icon: const Icon(Icons.forward_10_rounded),
              onPressed: () => unawaited(_send(RemoteAction.seekBy,
                  delta: const Duration(seconds: 10))),
            ),
            IconButton(
              iconSize: 30,
              tooltip: tr('Épisode suivant'),
              icon: const Icon(Icons.skip_next_rounded),
              onPressed: state.nextEpisode == null
                  ? null
                  : () => unawaited(_send(RemoteAction.nextEpisode)),
            ),
          ],
        ),
        if (state.skipIntro) ...[
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => unawaited(_send(RemoteAction.skipIntro)),
            icon: const Icon(AppIcons.forward, size: 18),
            label: Text(tr('Passer l’intro')),
          ),
        ],
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 10,
          children: [
            if (state.audio.length > 1 || state.subtitles.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => unawaited(showTvRemoteTracks(context,
                    session: _session,
                    choose: (action, track) =>
                        unawaited(_send(action, track: track)))),
                icon: const Icon(AppIcons.subtitles, size: 18),
                label: Text(tr('Audio et sous-titres')),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => unawaited(_openDetails(media)),
              icon: const Icon(AppIcons.info, size: 18),
              label: Text(tr('Voir la fiche')),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => unawaited(_resumeHere(state)),
              icon: const Icon(AppIcons.phone, size: 18),
              label: Text(tr('Reprendre ici')),
            ),
            OutlinedButton.icon(
              onPressed: () => unawaited(_stop()),
              icon: const Icon(AppIcons.stop, size: 18),
              label: Text(tr('Arrêter la lecture')),
            ),
          ],
        ),
      ],
    );
  }

  void _commitDrag() {
    // Le curseur appelle `onChanged` au toucher : sa valeur est là quand le
    // doigt se lève, après le traitement de l'évènement.
    scheduleMicrotask(() {
      final value = _dragging;
      if (!mounted || value == null) return;
      setState(() => _dragging = null);
      unawaited(
          _send(RemoteAction.seek, position: Duration(seconds: value.round())));
    });
  }
}

/// L'affiche du titre, floutée et assombrie, en fond.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
            child: Opacity(
              opacity: 0.55,
              child: AppNetworkImage(url: url, decodeWidth: 200),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.background.withValues(alpha: 0.35),
                  AppColors.background.withValues(alpha: 0.92),
                ],
              ),
            ),
          ),
        ],
      );
}
