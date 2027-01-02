import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../services/live_activity_watch.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import 'admin/now_playing_art.dart';
import 'admin/person_avatar.dart';
import 'live_playback_progress.dart';
import 'settings_ui.dart';

/// Une lecture en cours, sur l'image du titre : qui et sur quel appareil en
/// haut, quoi et où elle en est en bas.
class NowPlayingCard extends StatelessWidget {
  const NowPlayingCard(this.session, {super.key, required this.watch});

  final NowPlayingSession session;
  final LiveActivityWatch watch;

  /// La hauteur pour une largeur donnée : l'image garde ses proportions sur un
  /// téléphone, et une lecture seule n'occupe pas tout un écran de bureau.
  static double heightFor(double width) => (width * 0.8).clamp(250.0, 340.0);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: AppMotion.move(context, AppMotion.emphasis),
        curve: AppMotion.curve,
        builder: (_, t, child) => Opacity(
          opacity: t,
          child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: heightFor(width),
            child: Stack(
              fit: StackFit.expand,
              children: [
                NowPlayingArt(
                  mediaId: session.mediaId,
                  posterUrl: session.posterUrl,
                  width: width,
                  alive: session.advances,
                ),
                const _Shade(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Who(session, avatar: watch.avatarOf(session.userId)),
                      const Spacer(),
                      _What(session),
                      const SizedBox(height: 12),
                      LivePlaybackProgress(session: session, watch: watch),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// Le voile qui rend le texte lisible sur n'importe quelle image : léger en
/// haut, presque plein en bas.
class _Shade extends StatelessWidget {
  const _Shade();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, 0.36, 0.84],
            colors: [Color(0xA60A0A0A), Color(0x330A0A0A), Color(0xF00A0A0A)],
          ),
        ),
      );
}

class _Who extends StatelessWidget {
  const _Who(this.session, {required this.avatar});

  final NowPlayingSession session;
  final String avatar;

  @override
  Widget build(BuildContext context) {
    final device =
        session.deviceName.isNotEmpty ? session.deviceName : session.client;
    final since = DateTime.now().difference(session.startedAt);
    return Row(
      children: [
        // L'anneau est vert tant que la lecture avance. Il ne bat pas : la
        // barre et l'image bougent déjà.
        AnimatedContainer(
          duration: AppMotion.fade(context),
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: AppColors.background,
            shape: BoxShape.circle,
            border: Border.all(
              color: session.advances ? AppColors.success : AppColors.textMuted,
              width: 2,
            ),
          ),
          child: PersonAvatar(
            userId: session.userId,
            name: session.username,
            avatar: avatar,
            size: 40,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                session.username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w700,
                  shadows: _shadows,
                ),
              ),
              Text(
                [
                  if (device.isNotEmpty) device,
                  if (session.address.isNotEmpty || session.isLocal)
                    session.isLocal ? tr('à la maison') : tr('à distance'),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w500,
                  shadows: _shadows,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.posterTag,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            since.inMinutes < 1
                ? tr('à l’instant')
                : tr('Depuis {0}', [formatWatchTime(since.inSeconds)]),
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.caption,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  static const _shadows = [Shadow(color: Colors.black87, blurRadius: 6)];
}

class _What extends StatelessWidget {
  const _What(this.session);

  final NowPlayingSession session;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            session.headline,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.title1,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          if (session.detail.isNotEmpty)
            Text(
              session.detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary.withValues(alpha: 0.82),
                fontSize: AppType.subhead,
              ),
            ),
        ],
      );
}
