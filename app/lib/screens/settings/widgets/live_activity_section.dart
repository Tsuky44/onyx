import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../services/live_activity_watch.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import 'admin/fill_wrap.dart';
import 'media_thumb.dart';
import 'now_playing_card.dart';
import 'settings_ui.dart';

/// « En cours de lecture » : qui regarde quoi, en direct.
///
/// Se reconstruit à chaque réponse du serveur, pas à chaque seconde : le temps
/// qui défile est l'affaire de `LivePlaybackProgress`.
class LiveActivitySection extends StatelessWidget {
  const LiveActivitySection(this.watch, {super.key, this.lastPlay});

  final LiveActivityWatch watch;

  /// La dernière lecture finie, montrée quand personne ne regarde.
  final PlaybackHistoryEntry? lastPlay;

  /// La largeur d'une carte, au moins, quand il y en a plusieurs.
  static const double _cardWidth = 340;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: watch,
      builder: (context, _) {
        final sessions = watch.sessions;
        return SettingsGroup(
          title: tr('En cours de lecture'),
          trailing: LiveIndicator(
            link: watch.link,
            pulsing: sessions?.any((s) => s.advances) ?? false,
          ),
          children: [
            if (sessions == null)
              watch.link == ActivityLink.lost
                  ? SettingsEmptyNote(tr('Le serveur ne répond pas.'),
                      icon: Icons.cloud_off_rounded)
                  : const SettingsLoading()
            else if (sessions.isEmpty)
              _Nobody(lastPlay)
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                child: FillWrap(
                  columnsFor: (width) => width ~/ _cardWidth,
                  children: [
                    for (final session in sessions)
                      NowPlayingCard(
                        session,
                        key: ValueKey(session.sessionId),
                        watch: watch,
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Personne ne regarde : la carte dit la dernière lecture plutôt que rien.
class _Nobody extends StatelessWidget {
  const _Nobody(this.last);

  final PlaybackHistoryEntry? last;

  @override
  Widget build(BuildContext context) {
    final last = this.last;
    if (last == null) {
      return SettingsEmptyNote(tr('Personne ne regarde en ce moment.'),
          icon: Icons.nights_stay_outlined);
    }
    final title = last.showTitle.isEmpty ? last.title : last.showTitle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      child: Row(
        children: [
          MediaThumb(
            posterUrl: last.posterUrl,
            width: 48,
            isShow: last.showTitle.isNotEmpty,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Personne ne regarde en ce moment.'),
                  style: const TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  tr('Dernière lecture : {0}, par {1}, {2}',
                      [title, last.username, relativeTime(last.endedAt)]),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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
