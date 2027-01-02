import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../services/live_activity_watch.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../utils/live_playback_clock.dart';
import '../../../utils/on_screen.dart';
import 'settings_ui.dart';

/// L'avancement d'une lecture en cours : la barre, puis dessous le temps, qui
/// défile seconde par seconde tant que la lecture avance, comment l'image est
/// servie, et l'heure de fin.
///
/// Seule cette ligne se redessine, une fois par seconde, réveillée par une
/// minuterie à usage unique. En pause, hors de la vue ou sans nouvelles du
/// serveur, il n'y en a aucune.
class LivePlaybackProgress extends StatefulWidget {
  const LivePlaybackProgress({
    super.key,
    required this.session,
    required this.watch,
  });

  final NowPlayingSession session;
  final LiveActivityWatch watch;

  @override
  State<LivePlaybackProgress> createState() => _LivePlaybackProgressState();
}

class _LivePlaybackProgressState extends State<LivePlaybackProgress>
    with OnScreenState {
  /// Au-delà, la barre se déplace au lieu d'avancer d'une seconde.
  static const _jumpFrom = Duration(seconds: 4);

  late final LivePlaybackClock _clock =
      LivePlaybackClock(clock: widget.watch.clock);
  Timer? _timer;
  Duration _shown = Duration.zero;
  bool _jumped = false;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didChangeOnScreen(bool onScreen) => _follow();

  @override
  void didUpdateWidget(LivePlaybackProgress old) {
    super.didUpdateWidget(old);
    _follow();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _follow() {
    _clock.update(
      widget.session,
      receivedAt: widget.watch.receivedAt,
      linked: widget.watch.linked && isOnScreen,
    );
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final wait = _clock.untilNextSecond;
    // Une minuterie compte en millisecondes entières, arrondies vers le bas :
    // sans celle de plus, elle sonnerait juste avant la seconde.
    _timer = wait == null
        ? null
        : Timer(wait + const Duration(milliseconds: 1), _tick);
  }

  void _tick() {
    if (!mounted) return;
    setState(() {});
    _schedule();
  }

  /// Sous cette largeur, le temps, la méthode et l'heure de fin ne tiennent
  /// pas sur une ligne.
  static const double _wideFrom = 380;

  /// « Fin à 21:55 », à l'heure de cet écran et au rythme de la lecture.
  String _ending(_PlaybackState state, Duration position, int total) {
    final rate = widget.session.live?.rate ?? 1;
    if (state != _PlaybackState.playing || total <= 0 || rate <= 0) {
      return state == _PlaybackState.paused ? tr('En pause') : '';
    }
    final left = Duration(seconds: total) - position;
    return tr('Fin à {0}',
        [LocaleFormats.time(DateTime.now().add(left * (1 / rate)))]);
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final position = _clock.position;
    final step = position - _shown;
    _jumped = step > _jumpFrom || step < Duration.zero;
    _shown = position;

    final total = session.durationSeconds;
    final value = total <= 0
        ? 0.0
        : (position.inMilliseconds / (total * 1000)).clamp(0.0, 1.0);
    final time = total > 0
        ? '${formatPlaybackTime(position.inSeconds)} / ${formatPlaybackTime(total)}'
        : formatPlaybackTime(position.inSeconds);
    final state = _PlaybackState.of(session);
    final still = state != _PlaybackState.playing ||
        widget.watch.link == ActivityLink.lost;

    // Le lecteur d'écran lit l'état et les minutes : dite à la seconde, la
    // position serait annoncée sans fin.
    final served = [
      if (session.quality.isNotEmpty) session.quality,
      session.playMethod.label,
    ].join(' · ');
    final label = [
      state.label,
      if (total > 0)
        tr('à {0} min sur {1}', [position.inMinutes, total ~/ 60]),
      served,
    ].join(', ');

    return Semantics(
      container: true,
      label: label,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                // D'une seconde à l'autre la barre bouge de moins d'un point :
                // l'animer redessinerait la page sans arrêt pour rien. Un
                // saut, lui, glisse.
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: value),
                  duration: _jumped
                      ? AppMotion.move(context, AppMotion.emphasis)
                      : Duration.zero,
                  curve: AppMotion.curve,
                  builder: (_, value, __) => LinearProgressIndicator(
                    value: value,
                    minHeight: 5,
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                    color: still ? AppColors.textSecondary : AppColors.progress,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              DefaultTextStyle.merge(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textPrimary.withValues(alpha: 0.82),
                  fontSize: AppType.footnote,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                child: LayoutBuilder(builder: (context, constraints) {
                  final method = _Served(session, label: served);
                  final where = Row(
                    children: [
                      Icon(state.icon, size: 15, color: AppColors.textPrimary),
                      const SizedBox(width: 5),
                      Flexible(child: Text(time)),
                    ],
                  );
                  final ending = Text(_ending(state, position, total));
                  // Sur un téléphone, la méthode a sa propre ligne.
                  if (constraints.maxWidth < _wideFrom) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(child: where),
                          const SizedBox(width: 10),
                          ending,
                        ]),
                        const SizedBox(height: 3),
                        method,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(flex: 4, child: where),
                      Expanded(flex: 5, child: Center(child: method)),
                      Expanded(
                        flex: 4,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: ending,
                        ),
                      ),
                    ],
                  );
                }),
              ),
              if (state == _PlaybackState.silent) ...[
                const SizedBox(height: 4),
                Text(
                  state.label,
                  style: const TextStyle(
                    color: AppColors.warning,
                    fontSize: AppType.caption,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Ce que la lecture fait, pour l'icône et le lecteur d'écran.
enum _PlaybackState {
  playing,
  paused,
  waiting,
  silent;

  static _PlaybackState of(NowPlayingSession session) {
    if (session.silent) return silent;
    if (session.paused) return paused;
    return session.live?.rate == 0 ? waiting : playing;
  }

  IconData get icon => switch (this) {
        playing => Icons.play_arrow_rounded,
        paused => Icons.pause_rounded,
        waiting => Icons.hourglass_top_rounded,
        silent => Icons.cloud_off_rounded,
      };

  String get label => switch (this) {
        playing => tr('En lecture'),
        paused => tr('En pause'),
        waiting => tr('Chargement de la vidéo'),
        silent => tr('Plus de nouvelles de cet appareil'),
      };
}

/// Comment l'image est servie : « ● 4K HDR · Transcodage ».
class _Served extends StatelessWidget {
  const _Served(this.session, {required this.label});

  final NowPlayingSession session;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: playMethodColor(session.playMethod),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(child: Text(label)),
        ],
      );
}
