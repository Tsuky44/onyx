import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_motion.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/app_platform.dart';
import '../../../utils/format.dart';
import '../../../utils/poster_url.dart';
import '../../../widgets/global/app_network_image.dart';
import '../hooks/use_episode_navigation.dart';
import 'next_episode_layout.dart';
import 'next_episode_sizes.dart';
import 'onyx/onyx_capsule_button.dart';
import 'onyx/onyx_chrome_theme.dart';

/// La page de l'épisode suivant, au générique, « face à face » : l'épisode qui
/// finit continue dans sa vignette (`PlayerVideoStage`, sous la page) et
/// l'image de celui qui vient lui répond, grande, avec le compte à rebours dans
/// son disque de lecture. Les places sont celles de [NextEpisodeLayout]. Voir
/// `docs/adr/2026-12-01-fytroz-episode-suivant-plein-cadre.md`.
///
/// La page ne lance rien elle-même : le compte à rebours est celui du lecteur
/// (`EpisodeNavigationController`), elle le montre. Un geste le gèle, comme
/// partout.
class NextEpisodePage extends StatefulWidget {
  const NextEpisodePage({
    super.key,
    required this.layout,
    required this.nextEpisode,
    required this.onPlayNext,
    required this.onLater,
    this.showTitle,
    this.logoUrl,
    this.currentLabel,
    this.countdownSeconds,
    this.countdownTotal = EpisodeNavigationController.nextEpisodeCountdownSeconds,
    this.frozen = false,
  });

  /// Les places de tout ce que la page pose. Donné par le lecteur, qui range
  /// l'image dans [NextEpisodeLayout.video] : le même calcul, pas le sien.
  final NextEpisodeLayout layout;

  final HomeMediaItem nextEpisode;
  final VoidCallback onPlayNext;

  /// « Plus tard » : la page se range et ne revient pas pour cet épisode.
  final VoidCallback onLater;

  /// Le nom de la série, là où son logo manque ou n'est pas encore là.
  final String? showTitle;

  /// Le logo de la série : celui du chrome du lecteur, déjà en mémoire.
  final String? logoUrl;

  /// L'épisode qui finit, écrit contre sa vignette.
  final String? currentLabel;

  /// Les secondes qui restent avant l'enchaînement, ou nul quand rien ne
  /// compte : la minuterie de veille s'arrête après cet épisode.
  final int? countdownSeconds;
  final int countdownTotal;

  /// Quelqu'un a touché au lecteur : l'anneau s'efface, plus rien ne part
  /// tout seul.
  final bool frozen;

  /// « S2 E3 », ou le code de l'épisode quand il lui manque un numéro.
  static String? codeOf(Media media) {
    final season = media.effectiveSeasonNumber;
    final episode = media.effectiveEpisodeNumber;
    return season != null && season > 0 && episode != null && episode > 0
        ? tr('S{0} E{1}', [season, episode])
        : media.seasonEpisodeCode;
  }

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
    final layout = widget.layout;
    final next = widget.nextEpisode;
    final seconds = widget.countdownSeconds;
    final counting = seconds != null && !widget.frozen;
    final label = widget.currentLabel ?? '';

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
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _StagePainter(layout.video, layout.videoRadius),
                ),
              ),
              Positioned.fromRect(
                rect: layout.logo,
                child: _SeriesMark(
                  logoUrl: widget.logoUrl,
                  title: widget.showTitle ?? '',
                ),
              ),
              if (label.isNotEmpty)
                Positioned.fromRect(
                  rect: layout.videoLabel ?? layout.video,
                  child: IgnorePointer(
                    child: _VideoLabel(
                      label: tr('En cours · {0}', [label]),
                      layout: layout,
                    ),
                  ),
                ),
              Positioned.fromRect(
                rect: layout.image,
                child: _NextImage(
                  item: next,
                  layout: layout,
                  fraction: counting
                      ? _fraction(seconds, widget.countdownTotal)
                      : null,
                  remaining: counting ? Duration(seconds: seconds) : null,
                  onTap: widget.onPlayNext,
                ),
              ),
              Positioned.fromRect(
                rect: layout.text,
                child: _EpisodeText(item: next, layout: layout),
              ),
              Positioned.fromRect(
                rect: layout.play.expandToInclude(layout.later),
                child: OnyxControlsRow(
                  preferredFocus: _play,
                  child: Row(
                    children: [
                      SizedBox(
                        width: layout.play.width,
                        child: Semantics(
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
                            primary: true,
                            expanded: true,
                            height: layout.play.height,
                            labelSize: layout.sizes.playLabel,
                            focusNode: _play,
                            onPressed: widget.onPlayNext,
                          ),
                        ),
                      ),
                      const Spacer(),
                      SizedBox(
                        width: layout.later.width,
                        child: OnyxCapsuleButton(
                          key: const ValueKey('next-episode-later'),
                          label: tr('Plus tard'),
                          expanded: true,
                          height: layout.later.height,
                          labelSize: layout.sizes.laterLabel,
                          onPressed: widget.onLater,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static double _fraction(int seconds, int total) =>
      total <= 0 ? 0.0 : (seconds / total).clamp(0.0, 1.0);
}

/// Le fond uni de la page, percé à la place de la vignette : l'image du
/// générique se dessine SOUS la page, et sur les surfaces natives (ExoPlayer,
/// AetherEngine, la fenêtre de mpv) elle ne peut pas passer au-dessus.
///
/// Peint d'un trait plutôt que découpé : un fond uni n'a besoin ni d'un calque
/// ni d'un découpage à chaque image du film.
class _StagePainter extends CustomPainter {
  const _StagePainter(this.hole, this.radius);

  final Rect hole;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(RRect.fromRectAndRadius(hole, Radius.circular(radius))),
      Paint()..color = OnyxChromeTheme.nextEpisodeStage,
    );
  }

  @override
  bool shouldRepaint(_StagePainter oldDelegate) =>
      oldDelegate.hole != hole || oldDelegate.radius != radius;
}

/// Le logo de la série, ou son nom en toutes lettres tant qu'il n'est pas là.
/// Le même dessin que le chrome du lecteur, à la même place. Transparent aux
/// touchers, comme lui.
class _SeriesMark extends StatelessWidget {
  const _SeriesMark({required this.logoUrl, required this.title});

  final String? logoUrl;
  final String title;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final standIn = FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              key: const ValueKey('next-episode-show'),
              maxLines: 1,
              style: TextStyle(
                color: OnyxChromeTheme.title,
                fontSize: constraints.maxHeight * 0.46,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
          final url = logoUrl;
          if (url == null || url.isEmpty) return standIn;
          return AppNetworkImage(
            url: url,
            height: constraints.maxHeight,
            fit: BoxFit.contain,
            alignment: Alignment.centerLeft,
            fadeInDuration: AppMotion.micro,
            // La même image décodée que celle du chrome et de la fiche.
            decodeAtSourceSize: true,
            placeholder: standIn,
            errorWidget: standIn,
          );
        },
      ),
    );
  }
}

/// Le nom de l'épisode qui finit : au pied de sa vignette au format large,
/// au-dessus d'elle au format haut.
class _VideoLabel extends StatelessWidget {
  const _VideoLabel({required this.label, required this.layout});

  final String label;
  final NextEpisodeLayout layout;

  @override
  Widget build(BuildContext context) {
    final sizes = layout.sizes;
    final scale = sizes.scale;
    if (layout.tall) {
      return Text(
        label.toUpperCase(),
        key: const ValueKey('next-episode-current'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: OnyxChromeTheme.time,
          fontSize: sizes.label,
          fontWeight: FontWeight.w700,
          letterSpacing: sizes.label * 0.13,
          height: NextEpisodeSizes.labelLine,
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(layout.videoRadius),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: OnyxChromeTheme.shrunkVideoLabelScrim,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              math.max(10, 18 * scale),
              math.max(14, 36 * scale),
              math.max(10, 18 * scale),
              math.max(8, 14 * scale),
            ),
            child: SizedBox(
              width: double.infinity,
              child: Text(
                label,
                key: const ValueKey('next-episode-current'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: OnyxChromeTheme.title,
                  fontSize: sizes.label,
                  fontWeight: FontWeight.w600,
                  height: NextEpisodeSizes.labelLine,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// L'image de l'épisode qui vient, et son disque de lecture. La toucher lance
/// l'épisode ; la télécommande passe par « Lire », qui dit déjà la même chose :
/// l'image n'est ni une cible du focus, ni un second bouton pour un lecteur
/// d'écran.
class _NextImage extends StatelessWidget {
  const _NextImage({
    required this.item,
    required this.layout,
    required this.fraction,
    required this.remaining,
    required this.onTap,
  });

  final HomeMediaItem item;
  final NextEpisodeLayout layout;

  /// La part du délai qui reste, ou nul quand rien ne compte.
  final double? fraction;

  /// Le temps qui reste, ou nul quand rien ne compte.
  final Duration? remaining;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final api = Provider.of<ApiClient>(context, listen: false);
    final url = heroBackgroundUrl(item, serverBaseUrl: api.baseUrl);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const ValueKey('next-episode-image'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(layout.imageRadius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: OnyxChromeTheme.glassCard),
              if (url != null)
                AppNetworkImage(
                  url: url,
                  fit: BoxFit.cover,
                  // Sans image d'épisode, le serveur donne l'affiche de la
                  // série, en 2:3 : c'est en haut que sont les visages et le
                  // titre. Une image d'épisode est en 16:9, et n'y perd rien.
                  alignment: Alignment.topCenter,
                  // Sans image du tout, le disque suffit : un pictogramme
                  // d'erreur derrière lui se lirait comme une page cassée.
                  placeholder: const SizedBox.shrink(),
                  errorWidget: const SizedBox.shrink(),
                ),
              const ColoredBox(color: OnyxChromeTheme.nextEpisodeImageVeil),
              Center(
                child: _PlayDisc(
                  size: layout.discSize,
                  fraction: fraction,
                  remaining: remaining,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Le disque de lecture, cerné par le compte à rebours qui se vide jusqu'à
/// l'enchaînement. Sans compte à rebours (gelé, ou la minuterie de veille),
/// l'anneau reste vide : l'image n'attend plus que d'être touchée.
///
/// L'anneau se vide d'un seul mouvement, du moment où le compte démarre
/// jusqu'à zéro, plutôt que de rejouer une animation à chaque seconde : les
/// battements de la minuterie n'arrivent jamais pile à la fin de la
/// précédente, et l'arc marquait un temps à chaque cran. Il suit aussi
/// « réduire les animations » : c'est une jauge, pas un déplacement.
class _PlayDisc extends StatefulWidget {
  const _PlayDisc({
    required this.size,
    required this.fraction,
    required this.remaining,
  });

  final double size;
  final double? fraction;
  final Duration? remaining;

  @override
  State<_PlayDisc> createState() => _PlayDiscState();
}

class _PlayDiscState extends State<_PlayDisc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ring = AnimationController(
    vsync: this,
    value: 0,
    // Une jauge du temps qui reste : la raccourcir sous « réduire les
    // animations » la viderait avant que le compte n'arrive à zéro.
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_PlayDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.fraction == null) != (widget.fraction == null)) _sync();
  }

  /// Lance la descente quand le compte démarre, l'arrête quand il cesse. Les
  /// secondes qui tombent entre-temps n'y touchent pas.
  void _sync() {
    final fraction = widget.fraction;
    final remaining = widget.remaining;
    if (fraction == null || remaining == null) {
      _ring
        ..stop()
        ..value = 0;
      return;
    }
    _ring.value = fraction;
    if (remaining > Duration.zero) {
      _ring.animateTo(0, duration: remaining, curve: Curves.linear);
    }
  }

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _ring,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _DiscPainter(_ring.value),
        ),
      );
}

class _DiscPainter extends CustomPainter {
  const _DiscPainter(this.fraction);

  final double fraction;

  /// Le côté du disque dans la maquette, où ses cotes sont prises.
  static const double _model = 120;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / _model;
    final center = size.center(Offset.zero);
    canvas.drawCircle(
      center,
      52 * unit,
      Paint()..color = OnyxChromeTheme.nextEpisodeDisc,
    );
    final ring = Rect.fromCircle(center: center, radius: 55 * unit);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5 * unit
      ..color = OnyxChromeTheme.glassControlActive;
    canvas.drawArc(ring, 0, math.pi * 2, false, stroke);
    if (fraction > 0) {
      canvas.drawArc(
        ring,
        -math.pi / 2,
        math.pi * 2 * fraction,
        false,
        stroke
          ..strokeCap = StrokeCap.round
          ..color = OnyxChromeTheme.title,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(50 * unit, 40 * unit)
        ..lineTo(50 * unit, 80 * unit)
        ..lineTo(82 * unit, 60 * unit)
        ..close(),
      Paint()..color = OnyxChromeTheme.title,
    );
  }

  @override
  bool shouldRepaint(_DiscPainter oldDelegate) =>
      oldDelegate.fraction != fraction;
}

/// « ÉPISODE SUIVANT · S2 E3 · 50 MIN », le titre et le résumé, à la taille que
/// leur place permet ([NextEpisodeTextFit]).
class _EpisodeText extends StatelessWidget {
  const _EpisodeText({required this.item, required this.layout});

  final HomeMediaItem item;
  final NextEpisodeLayout layout;

  /// Moins d'une heure se dit en minutes, espace comprise : l'en-tête est en
  /// capitales, et « 50MIN » s'y lisait comme un code.
  static String _length(int seconds) => seconds < 3600
      ? tr('{0} min', [seconds ~/ 60])
      : formatDuration(seconds);

  @override
  Widget build(BuildContext context) {
    final media = item.media;
    final title = item.episodeTitle ?? media.title;
    final overview = media.overview?.trim() ?? '';
    final code = NextEpisodePage.codeOf(media);
    final seconds = item.effectiveDuration;
    final label = [
      tr('Épisode suivant'),
      if (code != null && code.isNotEmpty) code,
      if (seconds >= 60) _length(seconds),
    ].join(' · ').toUpperCase();

    final sizes = layout.sizes;
    final labelStyle = TextStyle(
      color: OnyxChromeTheme.time,
      fontSize: sizes.label,
      fontWeight: FontWeight.w700,
      letterSpacing: sizes.label * 0.13,
      height: NextEpisodeSizes.labelLine,
    );
    TextStyle titleStyle(double size) => TextStyle(
          color: OnyxChromeTheme.title,
          fontSize: size,
          fontWeight: FontWeight.w800,
          letterSpacing: size * -0.031,
          height: NextEpisodeSizes.titleLine,
        );
    final overviewStyle = TextStyle(
      color: OnyxChromeTheme.icon,
      fontSize: sizes.overview,
      height: NextEpisodeSizes.overviewLine,
    );

    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;
    final direction = Directionality.of(context);
    // Mesuré dans la police du thème, à la largeur accordée : le même calcul
    // que celui du [Text] affiché, donc la même réponse.
    int linesOf(String text, TextStyle style, double width) {
      if (text.isEmpty) return 0;
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: direction,
        textScaler: scaler,
      )..layout(maxWidth: math.max(1, width));
      final lines = painter.computeLineMetrics().length;
      painter.dispose();
      return lines;
    }

    final fit = NextEpisodeTextFit.of(
      height: layout.text.height,
      titleSize: sizes.title,
      label: NextEpisodeSizes.lineHeight(
          scaler, sizes.label, NextEpisodeSizes.labelLine),
      gap: sizes.gap,
      overviewLine: NextEpisodeSizes.lineHeight(
          scaler, sizes.overview, NextEpisodeSizes.overviewLine),
      overviewLines: linesOf(overview, overviewStyle, layout.overviewWidth),
      linesAt: (size) => linesOf(title, titleStyle(size), layout.text.width),
      lineAt: (size) => NextEpisodeSizes.lineHeight(
          scaler, size, NextEpisodeSizes.titleLine),
      keepOverview: !layout.compact,
    );

    // Tout est compté pour tenir. Ce qui déborderait quand même (une fenêtre
    // minuscule) est coupé, sans toucher les boutons ni la vignette.
    return ClipRect(
      child: OverflowBox(
        minHeight: 0,
        maxHeight: double.infinity,
        alignment: layout.tall ? Alignment.bottomLeft : Alignment.topLeft,
        child: Column(
          key: const ValueKey('next-episode-text'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle,
            ),
            SizedBox(height: sizes.gap),
            Text(
              title,
              key: const ValueKey('next-episode-title'),
              maxLines: fit.titleLines,
              overflow: TextOverflow.ellipsis,
              style: titleStyle(fit.titleSize),
            ),
            if (fit.overviewLines > 0) ...[
              SizedBox(height: sizes.gap),
              SizedBox(
                width: layout.overviewWidth,
                child: Text(
                  overview,
                  key: const ValueKey('next-episode-overview'),
                  maxLines: fit.overviewLines,
                  overflow: TextOverflow.ellipsis,
                  style: overviewStyle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
