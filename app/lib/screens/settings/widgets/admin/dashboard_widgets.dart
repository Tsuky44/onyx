import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';
import '../../../../theme/app_type.dart';
import '../../../../utils/format.dart';
import '../media_thumb.dart';
import '../settings_ui.dart';

/// Les pièces de la vue d'ensemble d'Activité : une lecture en cours, une
/// ligne « clé : valeur » de la carte du serveur, une ligne « à traiter » et
/// le point « en direct ».

/// Une lecture en cours. Sur une carte large, quatre colonnes qu'on lit de
/// gauche à droite : l'image, qui regarde quoi, comment c'est servi, où on en
/// est. Sur un téléphone, les deux dernières passent sous le titre.
class NowPlayingRow extends StatelessWidget {
  const NowPlayingRow(this.session, {super.key});

  final NowPlayingSession session;

  /// Sous cette largeur de carte, la méthode et la progression n'ont plus de
  /// colonne à elles.
  static const double _wideFrom = 620;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= _wideFrom;
      final info = _Info(session);
      final method = _Method(session);
      final progress = _Progress(session);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: wide
            ? Row(
                children: [
                  MediaThumb(
                    posterUrl: session.posterUrl,
                    width: 44,
                    isShow: session.showTitle.isNotEmpty,
                  ),
                  const SizedBox(width: 14),
                  Expanded(flex: 5, child: info),
                  const SizedBox(width: 16),
                  Expanded(flex: 3, child: method),
                  const SizedBox(width: 16),
                  Expanded(flex: 3, child: progress),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MediaThumb(
                    posterUrl: session.posterUrl,
                    width: 52,
                    isShow: session.showTitle.isNotEmpty,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        info,
                        const SizedBox(height: 8),
                        method,
                        const SizedBox(height: 8),
                        progress,
                      ],
                    ),
                  ),
                ],
              ),
      );
    });
  }
}

class _Info extends StatelessWidget {
  const _Info(this.session);

  final NowPlayingSession session;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          session.headline,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: AppType.body,
          ),
        ),
        if (session.detail.isNotEmpty)
          Text(
            session.detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.footnote),
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            UserAvatar(session.username, size: 18),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                [
                  session.username,
                  if (session.deviceName.isNotEmpty) session.deviceName,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: AppType.footnote),
              ),
            ),
            if (session.address.isNotEmpty) ...[
              const SizedBox(width: 6),
              Tooltip(
                message: session.address,
                child: Icon(
                  session.isLocal ? Icons.home_rounded : Icons.public_rounded,
                  size: 14,
                  color:
                      session.isLocal ? AppColors.textMuted : AppColors.warning,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _Method extends StatelessWidget {
  const _Method(this.session);

  final NowPlayingSession session;

  @override
  Widget build(BuildContext context) {
    final detail = [
      if (session.quality.isNotEmpty) session.quality,
      if (session.client.isNotEmpty) session.client,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsPill(session.playMethod.label,
            color: playMethodColor(session.playMethod)),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.footnote),
          ),
        ],
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.session);

  final NowPlayingSession session;

  @override
  Widget build(BuildContext context) {
    final positions = session.durationSeconds > 0
        ? '${formatPlaybackTime(session.positionSeconds)} / '
            '${formatPlaybackTime(session.durationSeconds)}'
        : formatPlaybackTime(session.positionSeconds);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                session.paused ? tr('En pause') : tr('En lecture'),
                style: const TextStyle(fontSize: AppType.footnote),
              ),
            ),
            Text(
              positions,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.footnote,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: session.progress),
            duration: AppMotion.move(context, AppMotion.emphasis),
            curve: AppMotion.curve,
            builder: (_, value, __) => LinearProgressIndicator(
              value: value,
              minHeight: 4,
              backgroundColor: Colors.white.withValues(alpha: 0.1),
              color: session.paused ? AppColors.textMuted : AppColors.progress,
            ),
          ),
        ),
      ],
    );
  }
}

/// Une ligne de la carte du serveur : ce qu'on mesure à gauche, sa valeur à
/// droite.
class AdminInfoRow extends StatelessWidget {
  const AdminInfoRow(this.label, this.value, {super.key, this.trailing});

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.subhead),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppType.subhead),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// Une chose qui attend une décision, avec son nombre : « 2 — Demandes
/// d'accès ». Le nombre est blanc quand il faut agir, orange quand c'est à
/// vérifier.
class AdminTodoTile extends StatelessWidget {
  const AdminTodoTile({
    super.key,
    required this.count,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.warning = false,
  });

  final int count;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final fill = warning
        ? AppColors.warning.withValues(alpha: 0.16)
        : AppColors.textPrimary;
    final ink = warning ? AppColors.warning : AppColors.background;
    return SettingsTile(
      leading: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          '$count',
          style: TextStyle(
            color: ink,
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
  }
}

/// « En direct » : le tableau de bord se tient à jour seul.
class AdminLiveDot extends StatefulWidget {
  const AdminLiveDot({super.key});

  @override
  State<AdminLiveDot> createState() => _AdminLiveDotState();
}

class _AdminLiveDotState extends State<AdminLiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.waitBreath,
  );

  // Une pulsation sans fin redessine le point à chaque image, aussi longtemps
  // que la page reste ouverte : arrêtée en mode léger (ADR-0086).
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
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
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            child: FadeTransition(
              opacity: Tween(begin: 0.35, end: 1.0).animate(_controller),
              child: Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: AppColors.success,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          Text(
            tr('En direct'),
            style: const TextStyle(
              color: AppColors.success,
              fontSize: AppType.footnote,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
