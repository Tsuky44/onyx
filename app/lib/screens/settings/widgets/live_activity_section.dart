import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../services/live_activity_watch.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import 'now_playing_card.dart';
import 'settings_ui.dart';

/// « En cours de lecture » : qui regarde quoi, en direct.
///
/// Se reconstruit à chaque réponse du serveur, pas à chaque seconde : le temps
/// qui défile est l'affaire de `LivePlaybackProgress`.
class LiveActivitySection extends StatelessWidget {
  const LiveActivitySection(this.watch, {super.key});

  final LiveActivityWatch watch;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: watch,
      builder: (context, _) {
        final sessions = watch.sessions;
        return SettingsGroup(
          icon: Icons.play_circle_outline_rounded,
          title: tr('En cours de lecture'),
          subtitle: sessions == null || sessions.isEmpty
              ? null
              : trPlural(sessions.length, '{0} lecture', '{0} lectures'),
          trailing: LiveIndicator(
            link: watch.link,
            pulsing: sessions?.any(_advances) ?? false,
          ),
          children: [
            if (sessions == null)
              watch.link == ActivityLink.lost
                  ? SettingsEmptyNote(tr('Le serveur ne répond pas.'),
                      icon: Icons.cloud_off_rounded)
                  : const SettingsLoading()
            else if (sessions.isEmpty)
              SettingsEmptyNote(tr('Aucune lecture en cours.'),
                  icon: Icons.nights_stay_outlined)
            else
              for (final session in sessions)
                NowPlayingCard(
                  session,
                  key: ValueKey(session.sessionId),
                  watch: watch,
                ),
          ],
        );
      },
    );
  }

  static bool _advances(NowPlayingSession session) =>
      !session.paused && !session.silent && session.live?.rate != 0;
}

/// Le voyant de la section. « EN DIRECT » ne s'affiche que tant que le serveur
/// répond, et ne bat que si une lecture avance : rien ne redessine l'écran
/// quand tout est en pause.
class LiveIndicator extends StatelessWidget {
  const LiveIndicator({super.key, required this.link, required this.pulsing});

  final ActivityLink link;
  final bool pulsing;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (link) {
      ActivityLink.connecting => (tr('CONNEXION…'), AppColors.textMuted),
      ActivityLink.live ||
      ActivityLink.polled =>
        (tr('EN DIRECT'), AppColors.success),
      ActivityLink.lost => (tr('CONNEXION PERDUE'), AppColors.warning),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Dot(
          color: color,
          pulsing: pulsing && link != ActivityLink.lost,
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: AppType.caption,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
          ),
        ),
      ],
    );
  }
}

class _Dot extends StatefulWidget {
  const _Dot({required this.color, required this.pulsing});

  final Color color;
  final bool pulsing;

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.waitBreath,
  );

  // Une pulsation sans fin redessine le point à chaque image, aussi longtemps
  // que la page reste ouverte : arrêtée en mode léger (ADR-0086), et quand
  // aucune lecture n'avance.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(_Dot old) {
    super.didUpdateWidget(old);
    _follow();
  }

  void _follow() {
    if (!widget.pulsing || AppMotion.reduced(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: FadeTransition(
        opacity: Tween(begin: 0.35, end: 1.0).animate(_controller),
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
