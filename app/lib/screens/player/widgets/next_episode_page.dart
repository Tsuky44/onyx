import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/app_platform.dart';
import '../../../utils/format.dart';
import '../../../utils/poster_url.dart';
import '../../../widgets/global/app_network_image.dart';
import '../hooks/use_episode_navigation.dart';
import 'onyx/onyx_capsule_button.dart';
import 'onyx/onyx_chrome_theme.dart';
import 'player_video_stage.dart';

/// La page de l'épisode suivant, au générique : l'image de l'épisode qui vient
/// occupe l'écran, le générique en cours se range en vignette en haut à droite
/// (`PlayerVideoStage`), et le bas à gauche porte le titre, le résumé et
/// « Lire », qui tient lui-même le compte à rebours dans son anneau. Voir
/// `docs/adr/2026-12-01-fytroz-episode-suivant-plein-cadre.md`.
///
/// La page ne lance rien elle-même : le compte à rebours est celui du lecteur
/// (`EpisodeNavigationController`), elle le montre. Un geste le gèle, comme
/// partout.
class NextEpisodePage extends StatefulWidget {
  const NextEpisodePage({
    super.key,
    required this.nextEpisode,
    required this.onPlayNext,
    required this.onLater,
    this.currentLabel,
    this.countdownSeconds,
    this.countdownTotal = EpisodeNavigationController.nextEpisodeCountdownSeconds,
    this.frozen = false,
  });

  final HomeMediaItem nextEpisode;
  final VoidCallback onPlayNext;

  /// « Plus tard » : la page se range et ne revient pas pour cet épisode.
  final VoidCallback onLater;

  /// L'épisode qui finit, écrit au pied de sa vignette.
  final String? currentLabel;

  /// Les secondes qui restent avant l'enchaînement, ou nul quand rien ne
  /// compte : la minuterie de veille s'arrête après cet épisode.
  final int? countdownSeconds;
  final int countdownTotal;

  /// Quelqu'un a touché au lecteur : l'anneau s'efface, plus rien ne part
  /// tout seul.
  final bool frozen;

  @override
  State<NextEpisodePage> createState() => _NextEpisodePageState();
}

class _NextEpisodePageState extends State<NextEpisodePage> {
  final FocusNode _play = FocusNode(debugLabel: 'next-episode-play');

  @override
  void initState() {
    super.initState();
    // Demandé, pas `autofocus` : le lecteur tient déjà le focus. Sans cela la
    // télécommande n'aurait rien sous OK devant une page qui vient d'arriver.
    // Pas sur un écran tenu en main : personne n'y a de touche à presser, et
    // le focus y dessinerait un anneau que nul n'a demandé.
    if (AppPlatform.isMobile && !TvMode.isTv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _play.requestFocus();
    });
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final next = widget.nextEpisode;
    final media = next.media;
    final title = next.episodeTitle ?? media.title;
    final code = media.seasonEpisodeCode;
    final duration = next.effectiveDuration;
    final meta = [
      if ((next.showTitle ?? '').isNotEmpty) next.showTitle!,
      if (code != null && code.isNotEmpty) code,
      if (duration > 0) formatDuration(duration),
    ].join(' · ');
    final overview = media.overview?.trim() ?? '';
    final seconds = widget.countdownSeconds;
    final counting = seconds != null && !widget.frozen;

    return Positioned.fill(
      child: Material(
        type: MaterialType.transparency,
        child: TweenAnimationBuilder<double>(
          // L'image rétrécit en 320 ms ; la page arrive en fondu par-dessus
          // plutôt que de couvrir d'un coup une image encore en mouvement.
          tween: Tween(begin: 0, end: 1),
          duration: AppMotion.fade(context, AppMotion.emphasis),
          curve: AppMotion.curve,
          builder: (context, opacity, child) =>
              Opacity(opacity: opacity, child: child),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              final hole = PlayerVideoStage.visibleFrameFor(
                size,
                scale: PlayerVideoStage.nextEpisodeScale,
                alignment: PlayerVideoStage.nextEpisodeAlignment,
              );
              // Un téléphone couché : mêmes blocs, à la taille d'un doigt et
              // d'un écran de 390 de haut, au lieu de la page réduite d'un
              // bloc qui rendait le texte illisible.
              final compact = size.height < 480;
              final insets = MediaQuery.paddingOf(context);
              final side = (compact ? 24.0 : 80.0) + insets.left;
              final bottom = (compact ? 20.0 : 72.0) + insets.bottom;
              final label = widget.currentLabel;
              return Stack(
                children: [
                  Positioned.fill(
                    child: ClipPath(
                      clipper: _HoleClipper(hole),
                      child: _Backdrop(item: next),
                    ),
                  ),
                  if (label != null && label.isNotEmpty)
                    Positioned.fromRect(
                      rect: hole,
                      child: IgnorePointer(
                        child: _VideoLabel(label: label, compact: compact),
                      ),
                    ),
                  Positioned(
                    left: side,
                    bottom: bottom,
                    width: math.min(620, size.width * 0.62),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Épisode suivant').toUpperCase(),
                          style: TextStyle(
                            color: OnyxChromeTheme.meta,
                            fontSize:
                                compact ? AppType.footnote : AppType.body,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.6,
                          ),
                        ),
                        SizedBox(height: compact ? 4 : 10),
                        Text(
                          title,
                          key: const ValueKey('next-episode-title'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: OnyxChromeTheme.title,
                            fontSize:
                                compact ? AppType.display : AppType.stageTitle,
                            fontWeight: FontWeight.w800,
                            letterSpacing: compact ? -0.6 : -1.4,
                            height: 1.06,
                          ),
                        ),
                        if (meta.isNotEmpty) ...[
                          SizedBox(height: compact ? 6 : 14),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: OnyxChromeTheme.time,
                              fontSize:
                                  compact ? AppType.body : AppType.headline,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (overview.isNotEmpty) ...[
                          SizedBox(height: compact ? 8 : 16),
                          Text(
                            overview,
                            key: const ValueKey('next-episode-overview'),
                            maxLines: compact ? 2 : 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: OnyxChromeTheme.icon,
                              fontSize:
                                  compact ? AppType.body : AppType.headline,
                              height: 1.5,
                            ),
                          ),
                        ],
                        SizedBox(height: compact ? 14 : 28),
                        OnyxControlsRow(
                          preferredFocus: _play,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Semantics(
                                label: seconds == null
                                    ? null
                                    : widget.frozen
                                        ? tr('Lecture automatique en pause')
                                        : tr('Lecture dans {0} s', [seconds]),
                                child: OnyxCapsuleButton(
                                  key: const ValueKey('next-episode-play'),
                                  label: counting
                                      ? tr('Lire dans {0} s', [seconds])
                                      : tr('Lire'),
                                  leadingBuilder: (ink) => _PlayRing(
                                    fraction: counting
                                        ? _fraction(seconds, widget.countdownTotal)
                                        : null,
                                    ink: ink,
                                  ),
                                  primary: true,
                                  large: true,
                                  focusNode: _play,
                                  onPressed: widget.onPlayNext,
                                ),
                              ),
                              const SizedBox(width: 12),
                              OnyxCapsuleButton(
                                key: const ValueKey('next-episode-later'),
                                label: tr('Plus tard'),
                                large: true,
                                onPressed: widget.onLater,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  static double _fraction(int seconds, int total) =>
      total <= 0 ? 0.0 : (seconds / total).clamp(0.0, 1.0);
}

/// L'image de l'épisode qui vient, en plein cadre, sous ses deux voiles.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.item});

  final HomeMediaItem item;

  @override
  Widget build(BuildContext context) {
    final api = Provider.of<ApiClient>(context, listen: false);
    final url = heroBackgroundUrl(item, serverBaseUrl: api.baseUrl);
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: OnyxChromeTheme.stage),
        if (url != null)
          AppNetworkImage(
            url: url,
            fit: BoxFit.cover,
            // Sans image, le fond charbon suffit : un pictogramme d'erreur
            // derrière le titre se lirait comme une page cassée.
            placeholder: const SizedBox.shrink(),
            errorWidget: const SizedBox.shrink(),
          ),
        const DecoratedBox(
          decoration:
              BoxDecoration(gradient: OnyxChromeTheme.nextEpisodeSideScrim),
        ),
        const DecoratedBox(
          decoration:
              BoxDecoration(gradient: OnyxChromeTheme.nextEpisodeBottomScrim),
        ),
      ],
    );
  }
}

/// Le fond est découpé là où tombe le générique rétréci, qui se dessine
/// dessous : sans ce trou, l'image de l'épisode suivant le couvrirait.
class _HoleClipper extends CustomClipper<Path> {
  const _HoleClipper(this.hole);

  final Rect hole;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addRRect(RRect.fromRectAndRadius(
      hole,
      const Radius.circular(PlayerVideoStage.shrunkRadius),
    ));

  @override
  bool shouldReclip(_HoleClipper oldClipper) => oldClipper.hole != hole;
}

/// Le nom de l'épisode qui finit, au pied de sa vignette.
class _VideoLabel extends StatelessWidget {
  const _VideoLabel({required this.label, required this.compact});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(PlayerVideoStage.shrunkRadius),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: OnyxChromeTheme.shrunkVideoLabelScrim,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, compact ? 14 : 24, 12, 10),
            child: SizedBox(
              width: double.infinity,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: OnyxChromeTheme.icon,
                  fontSize: compact ? AppType.caption : AppType.subhead,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Le triangle de « Lire » dans l'anneau du compte à rebours, qui se vide
/// jusqu'à l'enchaînement. Sans compte à rebours (gelé, ou la minuterie de
/// veille), l'anneau reste vide : le bouton n'attend plus que d'être pressé.
class _PlayRing extends StatelessWidget {
  const _PlayRing({required this.fraction, required this.ink});

  /// La part du délai qui reste, ou nul quand rien ne compte.
  final double? fraction;
  final Color ink;

  static const double _size = 36;

  @override
  Widget build(BuildContext context) {
    final target = fraction;
    return SizedBox(
      width: _size,
      height: _size,
      child: TweenAnimationBuilder<double>(
        // Une seconde par cran, sans courbe : l'arc avance à vitesse
        // constante entre deux battements du compte à rebours.
        tween: Tween<double>(end: target ?? 0),
        duration: target == null ? Duration.zero : const Duration(seconds: 1),
        builder: (context, value, child) => CustomPaint(
          painter: _RingPainter(value, ink),
          child: child,
        ),
        child: Center(
          child: Icon(Icons.play_arrow_rounded, size: 22, color: ink),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.fraction, this.ink);

  final double fraction;
  final Color ink;

  static const double _stroke = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(_stroke / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..color = ink.withValues(alpha: 0.18);
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    if (fraction <= 0) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..color = ink;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * fraction, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.fraction != fraction || oldDelegate.ink != ink;
}
