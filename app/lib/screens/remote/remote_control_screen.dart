import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../services/api_client.dart';
import '../../services/remote_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../utils/on_screen.dart';
import '../../utils/poster_url.dart';
import '../../widgets/global/app_network_image.dart';
import '../../widgets/global/app_slider.dart';
import '../../widgets/global/remote_device_info.dart';
import 'tv_remote_screen.dart';

/// Ouvre la télécommande d'un appareil. [expectedMediaId] est le média qu'on
/// vient d'y envoyer : tant qu'il n'a pas commencé, l'écran dit qu'il l'attend.
void openRemoteControl(
  NavigatorState navigator, {
  required ApiClient api,
  required RemoteDevice device,
  int? expectedMediaId,
}) {
  // La télé pilotée a sa télécommande complète, qui suit la session ; les
  // autres appareils (« Lire sur un autre appareil ») gardent celle-ci.
  final session = RemoteSession.instance;
  if (session != null && session.device?.id == device.id) {
    unawaited(openTvRemote(navigator,
        session: session, expectedMediaId: expectedMediaId));
    return;
  }
  navigator.push(
    MaterialPageRoute(
      builder: (_) => RemoteControlScreen(
        api: api,
        device: device,
        expectedMediaId: expectedMediaId,
      ),
    ),
  );
}

/// Après « Lire sur un autre appareil » : cet appareil devient celui que l'on
/// pilote, comme depuis « Piloter un appareil » — mini-lecteur, télécommande
/// complète, et les lectures suivantes partent sur lui. Si la connexion est
/// refusée (serveur trop ancien, compte changé), la télécommande simple
/// s'ouvre quand même : l'envoi a déjà eu lieu.
Future<void> connectAndOpenRemoteControl(
  NavigatorState navigator, {
  required ApiClient api,
  required RemoteDevice device,
  int? expectedMediaId,
}) async {
  final session = RemoteSession.instance;
  if (session != null && session.device?.id != device.id) {
    try {
      await session.connect(device);
    } catch (e) {
      debugPrint('RemoteControl: connect: $e');
    }
  }
  if (!navigator.mounted) return;
  openRemoteControl(navigator,
      api: api, device: device, expectedMediaId: expectedMediaId);
}

/// La télécommande : ce que l'autre appareil lit, avec pause, ±10 s, la barre
/// de temps et l'arrêt.
class RemoteControlScreen extends StatefulWidget {
  const RemoteControlScreen({
    super.key,
    required this.api,
    required this.device,
    this.expectedMediaId,
  });

  final ApiClient api;
  final RemoteDevice device;
  final int? expectedMediaId;

  @override
  State<RemoteControlScreen> createState() => _RemoteControlScreenState();
}

class _RemoteControlScreenState extends State<RemoteControlScreen>
    with OnScreenState<RemoteControlScreen> {
  static const Duration _pollEvery = Duration(seconds: 2);

  /// Le temps qu'un ordre atteigne l'appareil et que son lecteur l'annonce :
  /// d'ici là, une réponse décrit encore l'état d'avant.
  static const Duration _settle = Duration(milliseconds: 2500);

  /// Au-delà, le média envoyé n'a pas démarré.
  static const Duration _launchLimit = Duration(seconds: 25);

  RemoteDevice? _device;
  RemotePlaying? _playing;
  String? _problem;
  bool _loading = false;
  Timer? _timer;

  /// Depuis quand [_playing] a été lu, pour avancer la barre entre deux
  /// réponses.
  final Stopwatch _since = Stopwatch();
  final Stopwatch _opened = Stopwatch()..start();
  DateTime? _holdUntil;
  double? _dragging;
  late bool _awaiting = widget.expectedMediaId != null;

  @override
  void didChangeOnScreen(bool onScreen) {
    _timer?.cancel();
    if (!onScreen) return;
    unawaited(_load());
    // Un tic par seconde pour la barre, une relecture un tic sur deux.
    var ticks = 0;
    _timer = Timer.periodic(_pollEvery ~/ 2, (_) {
      if (!mounted) return;
      ticks++;
      if (ticks.isEven) {
        unawaited(_load());
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final device = await widget.api.getRemoteDevice(widget.device.id);
      if (!mounted) return;
      setState(() => _apply(device));
    } catch (e) {
      debugPrint('RemoteControl: state: $e');
      if (!mounted) return;
      if (e is DioException && e.response?.statusCode == 404) {
        setState(() => _problem = tr('Cet appareil n’est plus connecté.'));
      }
    } finally {
      _loading = false;
    }
  }

  void _apply(RemoteDevice device) {
    _device = device;
    final next = device.playing;
    if (_awaiting) {
      if (next?.mediaId == widget.expectedMediaId) {
        _awaiting = false;
      } else if (_opened.elapsed < _launchLimit) {
        return;
      } else {
        _awaiting = false;
        _problem = tr(
            'La lecture n’a pas démarré. Vérifiez qu’Onyx est '
            'ouvert sur {0}.',
            [remoteDeviceName(widget.device)]);
        return;
      }
    }
    final hold = _holdUntil;
    if (hold != null && DateTime.now().isBefore(hold)) return;
    _problem = device.reachable
        ? null
        : tr('Onyx n’est plus ouvert sur {0}.',
            [remoteDeviceName(widget.device)]);
    _playing = next;
    _since
      ..reset()
      ..start();
  }

  Duration get _position {
    final playing = _playing;
    if (playing == null) return Duration.zero;
    var at = playing.position;
    if (!playing.paused) at += _since.elapsed;
    if (playing.duration > Duration.zero && at > playing.duration) {
      at = playing.duration;
    }
    return at;
  }

  Future<void> _command(RemoteAction action, {Duration? seekTo}) async {
    final playing = _playing;
    if (playing == null) return;
    // L'écran suit le doigt, puis la réponse du serveur le réconcilie.
    final at = seekTo ?? _position;
    setState(() {
      _playing = playing.copyWith(
        position: at,
        paused: switch (action) {
          RemoteAction.pause => true,
          RemoteAction.resume => false,
          _ => playing.paused,
        },
      );
      _since
        ..reset()
        ..start();
      _holdUntil = DateTime.now().add(_settle);
    });
    try {
      await widget.api
          .sendRemoteCommand(widget.device.id, action: action, position: at);
      if (action == RemoteAction.stop && mounted) Navigator.of(context).pop();
    } catch (e) {
      debugPrint('RemoteControl: ${action.name}: $e');
      if (!mounted) return;
      setState(() {
        _holdUntil = null;
        _problem = tr('La commande n’a pas atteint l’appareil.');
      });
      unawaited(_load());
    }
  }

  void _seekBy(Duration step) {
    var target = _position + step;
    if (target < Duration.zero) target = Duration.zero;
    unawaited(_command(RemoteAction.seek, seekTo: target));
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
    final name = remoteDeviceName(_device ?? widget.device);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: Text(name),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _body(name),
            ),
          ),
        ),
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
    if (_awaiting) {
      return _message(tr('Lancement sur {0}…', [name]), busy: true);
    }
    final playing = _playing;
    if (playing == null) {
      return _message(_problem ?? tr('Rien n’est en lecture sur {0}.', [name]));
    }
    final total = playing.duration.inSeconds.toDouble();
    final shown = _dragging ?? _position.inSeconds.toDouble();
    final poster =
        cardPosterUrl(playing.posterUrl, serverBaseUrl: widget.api.baseUrl);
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
          remotePlayingTitle(playing),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: AppType.title3, fontWeight: FontWeight.w700),
        ),
        if (_problem != null) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(_problem!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary)),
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
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_clock(Duration(seconds: shown.round()))),
            Text(_clock(playing.duration),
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
              onPressed: () => _seekBy(const Duration(seconds: -10)),
            ),
            const SizedBox(width: 20),
            IconButton.filled(
              iconSize: 40,
              tooltip: playing.paused ? tr('Lecture') : tr('Pause'),
              icon: Icon(playing.paused ? AppIcons.play : AppIcons.pause),
              onPressed: () => unawaited(_command(
                  playing.paused ? RemoteAction.resume : RemoteAction.pause)),
            ),
            const SizedBox(width: 20),
            IconButton(
              iconSize: 36,
              tooltip: tr('Avancer de 10 secondes'),
              icon: const Icon(Icons.forward_10_rounded),
              onPressed: () => _seekBy(const Duration(seconds: 10)),
            ),
          ],
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: () => unawaited(_command(RemoteAction.stop)),
          icon: const Icon(AppIcons.stop),
          label: Text(tr('Arrêter la lecture')),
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
      unawaited(_command(RemoteAction.seek,
          seekTo: Duration(seconds: value.round())));
    });
  }
}
