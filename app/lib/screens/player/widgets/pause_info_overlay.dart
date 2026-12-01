import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../widgets/global/app_network_image.dart';
import '../pause_info_content.dart';
import 'onyx/onyx_chrome_theme.dart';
import 'pause_clock_veil.dart';

/// L'écran « Vous regardez » posé sur un titre laissé en pause (ADR-0137),
/// dans son dessin du 2026-12-01 : un voile presque opaque où l'heure se
/// découpe sur l'image, la fiche dessous, et en bas la barre du temps avec
/// ses chapitres. Voir
/// `docs/adr/2026-12-01-fytroz-pause-l-heure-decoupee-dans-l-image.md`.
///
/// Il ne prend aucun geste : un clic traverse jusqu'à l'image (qui relance la
/// lecture sur un ordinateur), et c'est le lecteur qui le retire au premier
/// mouvement. Pas de verre ni de flou (ADR-0048).
class PauseInfoOverlay extends StatefulWidget {
  const PauseInfoOverlay({
    super.key,
    required this.content,
    required this.visible,
    required this.isTv,
    this.clock = DateTime.now,
  });

  final PauseInfoContent content;
  final bool visible;

  /// Sur un téléviseur, OK relance la lecture ; ailleurs, Espace.
  final bool isTv;

  /// L'heure qu'il est. Injectable : un test n'attend pas la minute suivante.
  final DateTime Function() clock;

  static const Color _muted = OnyxChromeTheme.meta;
  static const Color _soft = OnyxChromeTheme.time;

  /// La largeur de la carte de l'épisode suivant, à droite de la fiche.
  static const double _nextCardWidth = 340;

  @override
  State<PauseInfoOverlay> createState() => _PauseInfoOverlayState();
}

class _PauseInfoOverlayState extends State<PauseInfoOverlay> {
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    _syncClock();
  }

  @override
  void didUpdateWidget(PauseInfoOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) _syncClock();
  }

  /// L'heure ne bat que tant que l'écran est à l'image : monté mais invisible
  /// pendant toute une pause, il ne réveille rien.
  void _syncClock() {
    _minute?.cancel();
    _minute = null;
    if (!widget.visible) return;
    final now = widget.clock();
    // À la minute suivante, puis de minute en minute : chaque battement se
    // recale sur l'horloge plutôt que de dériver.
    final wait = Duration(
      seconds: 60 - now.second,
      milliseconds: -now.millisecond,
    );
    _minute = Timer(wait, () {
      if (!mounted) return;
      setState(() {});
      _syncClock();
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = widget.content;
    final now = widget.clock();
    final time = formatEndClock(0, now: now);
    return IgnorePointer(
      child: AnimatedOpacity(
        key: const ValueKey('pause-info'),
        opacity: widget.visible ? 1 : 0,
        duration: AppMotion.fade(context, AppMotion.emphasis),
        curve: AppMotion.curve,
        child: LayoutBuilder(builder: (context, constraints) {
          final size = constraints.biggest;
          final pad = (size.width * 0.06).clamp(24.0, 80.0);
          final fontSize = PauseClockVeil.fontSizeFor(size);
          final clockTop = pad * 0.55;
          final summaryTop =
              clockTop + PauseClockVeil.heightFor(fontSize) + 28;
          final hasNext = content.nextEpisodeTitle != null;
          // La carte de l'épisode suivant ne se pose à droite que si la
          // fiche garde une colonne lisible ; sinon elle s'efface.
          final showNext = hasNext &&
              size.width - pad * 2 - PauseInfoOverlay._nextCardWidth - 40 >=
                  360;
          final column = math.min(
            640.0,
            size.width -
                pad * 2 -
                (showNext ? PauseInfoOverlay._nextCardWidth + 40 : 0),
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                label: tr('Il est {0}', [time]),
                child: PauseClockVeil(
                  key: const ValueKey('pause-info-clock'),
                  time: time,
                  origin: Offset(pad - fontSize * 0.04, clockTop),
                  fontSize: fontSize,
                ),
              ),
              Positioned(
                top: pad * 0.9,
                right: pad,
                child: _Status(now: now, endClock: content.endClock),
              ),
              Positioned(
                left: pad,
                top: summaryTop,
                bottom: pad * 0.7 + 80,
                width: column,
                child: _Summary(content: content),
              ),
              if (showNext)
                Positioned(
                  right: pad,
                  top: summaryTop + 6,
                  width: PauseInfoOverlay._nextCardWidth,
                  child: _NextEpisodeCard(
                    title: content.nextEpisodeTitle!,
                    meta: content.nextEpisodeMeta,
                    stillUrl: content.nextEpisodeStillUrl,
                  ),
                ),
              Positioned(
                left: pad,
                right: pad,
                bottom: pad * 0.7,
                child: _Footer(content: content, isTv: widget.isTv),
              ),
            ],
          );
        }),
      ),
    );
  }
}

/// En haut à droite : « En pause », la date, et l'heure à laquelle le titre
/// finirait si la lecture reprenait maintenant.
class _Status extends StatelessWidget {
  const _Status({required this.now, this.endClock});

  final DateTime now;
  final String? endClock;

  @override
  Widget build(BuildContext context) {
    const line = TextStyle(
      color: PauseInfoOverlay._muted,
      fontSize: AppType.callout,
      fontWeight: FontWeight.w500,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.pause_rounded,
                size: 18, color: PauseInfoOverlay._soft),
            const SizedBox(width: 8),
            Text(
              tr('En pause').toUpperCase(),
              style: const TextStyle(
                color: PauseInfoOverlay._soft,
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(LocaleFormats.weekdayDate(now), style: line),
        if (endClock != null) ...[
          const SizedBox(height: 4),
          Text(
            tr('Fin vers {0}', [endClock!]),
            key: const ValueKey('pause-info-end'),
            style: line,
          ),
        ],
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.content});

  final PauseInfoContent content;

  @override
  Widget build(BuildContext context) {
    final c = content;
    final eyebrow = [
      if (c.showTitle != null) c.showTitle!,
      if (c.episodeLine != null) c.episodeLine!,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow.isNotEmpty) ...[
          Text(
            eyebrow.toUpperCase(),
            key: const ValueKey('pause-info-eyebrow'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: PauseInfoOverlay._muted,
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w700,
              letterSpacing: 3,
            ),
          ),
          const SizedBox(height: 10),
        ],
        // Un film se présente par son logo ; un épisode, par son titre sous
        // le nom de sa série.
        if (c.isEpisode)
          _title(c)
        else
          _TitleLogo(url: c.logoUrl, height: 72, fallback: _title(c)),
        const SizedBox(height: 12),
        _MetaRow(content: c),
        if (c.tagline != null) ...[
          const SizedBox(height: 12),
          Text(
            '« ${c.tagline!} »',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: OnyxChromeTheme.title,
              fontSize: AppType.headline,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        if (c.overview != null) ...[
          const SizedBox(height: 12),
          // Le résumé prend ce qui reste et se coupe plutôt que de pousser
          // le générique hors de l'écran.
          Flexible(
            child: Text(
              c.overview!,
              key: const ValueKey('pause-info-overview'),
              overflow: TextOverflow.fade,
              style: const TextStyle(
                color: OnyxChromeTheme.icon,
                fontSize: AppType.headline,
                height: 1.55,
              ),
            ),
          ),
        ],
        if (c.director != null) ...[
          const SizedBox(height: 12),
          _Credit(label: tr('Réalisation'), value: c.director!),
        ],
        if (c.cast != null) ...[
          const SizedBox(height: 6),
          _Credit(label: tr('Avec'), value: c.cast!),
        ],
      ],
    );
  }
}

Widget _title(PauseInfoContent c) {
  return Text(
    c.title,
    key: const ValueKey('pause-info-title'),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(
      color: OnyxChromeTheme.title,
      fontSize: AppType.hero,
      height: 1.08,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
    ),
  );
}

/// Le logo-titre TMDB, à gauche, à sa hauteur et jamais plus large que la
/// colonne. Le texte tient la place tant qu'il charge, et la garde si le
/// titre n'en a pas : l'écran ne saute pas et ne reste jamais vide.
class _TitleLogo extends StatelessWidget {
  const _TitleLogo({
    required this.url,
    required this.height,
    required this.fallback,
  });

  final String? url;
  final double height;
  final Widget fallback;

  static const double _maxWidth = 460;

  @override
  Widget build(BuildContext context) {
    final logo = url;
    if (logo == null || logo.isEmpty) return fallback;
    return ConstrainedBox(
      key: const ValueKey('pause-info-logo'),
      constraints: BoxConstraints(maxWidth: _maxWidth, maxHeight: height),
      child: AppNetworkImage(
        url: logo,
        height: height,
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        fadeInDuration: const Duration(milliseconds: 120),
        // La même image que le chrome du lecteur et l'en-tête de la fiche :
        // décodée à sa taille, elle est déjà en mémoire.
        decodeAtSourceSize: true,
        placeholder: fallback,
        errorWidget: fallback,
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.content});

  final PauseInfoContent content;

  @override
  Widget build(BuildContext context) {
    final rating = content.ratingLabel;
    const style = TextStyle(
      color: PauseInfoOverlay._soft,
      fontSize: AppType.callout,
      fontWeight: FontWeight.w500,
    );
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (content.meta.isNotEmpty)
          Text(content.meta.join('  ·  '), style: style),
        if (rating != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.star_rounded, size: 17, color: AppColors.rating),
              const SizedBox(width: 4),
              Text(
                rating,
                style: const TextStyle(
                  color: AppColors.rating,
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _Credit extends StatelessWidget {
  const _Credit({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(children: [
        TextSpan(
          text: '$label   ',
          style: const TextStyle(color: PauseInfoOverlay._muted),
        ),
        TextSpan(text: value),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: PauseInfoOverlay._soft,
        fontSize: AppType.callout,
      ),
    );
  }
}

/// Le pied de l'écran : la barre du temps sur toute la largeur, coupée à
/// chaque chapitre, puis ce qui reste et la touche qui relance.
class _Footer extends StatelessWidget {
  const _Footer({required this.content, required this.isTv});

  final PauseInfoContent content;
  final bool isTv;

  @override
  Widget build(BuildContext context) {
    final c = content;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _ChapterBarPainter.height,
          child: CustomPaint(
            key: const ValueKey('pause-info-bar'),
            painter: _ChapterBarPainter(
              progress: c.progress,
              marks: c.chapterMarks,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            // Le temps restant cède la place plutôt que de pousser la touche
            // hors d'une fenêtre étroite.
            Expanded(
              child: Text(
                c.remaining ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: OnyxChromeTheme.icon,
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 16),
            _ResumeHint(keyLabel: isTv ? tr('OK') : tr('Espace')),
          ],
        ),
      ],
    );
  }
}

/// La barre du temps de l'écran de pause : un trait par chapitre, séparés
/// d'un jour, la part déjà vue en blanc. Sans chapitre, un seul trait.
class _ChapterBarPainter extends CustomPainter {
  const _ChapterBarPainter({required this.progress, required this.marks});

  final double progress;
  final List<double> marks;

  static const double height = 4;
  static const double _gap = 4;
  static const Radius _radius = Radius.circular(2);

  /// Les bornes des traits, de 0 à 1. Un repère collé à un bord ou à son
  /// voisin ne coupe rien : il donnerait un trait plus court que le jour.
  List<double> _bounds(double width) {
    final min = width <= 0 ? 1.0 : (_gap * 3) / width;
    final bounds = <double>[0];
    for (final mark in [...marks]..sort()) {
      if (mark - bounds.last >= min && 1 - mark >= min) bounds.add(mark);
    }
    return bounds..add(1);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final track = Paint()..color = OnyxChromeTheme.progressTrack;
    final played = Paint()..color = OnyxChromeTheme.progressPlayed;
    final bounds = _bounds(size.width);
    final playedTo = size.width * progress.clamp(0.0, 1.0);
    for (var i = 0; i < bounds.length - 1; i++) {
      final left = size.width * bounds[i] + (i == 0 ? 0 : _gap / 2);
      final right = size.width * bounds[i + 1] -
          (i == bounds.length - 2 ? 0 : _gap / 2);
      if (right <= left) continue;
      canvas.drawRRect(
        RRect.fromLTRBR(left, 0, right, size.height, _radius),
        track,
      );
      if (playedTo > left) {
        canvas.drawRRect(
          RRect.fromLTRBR(
              left, 0, math.min(right, playedTo), size.height, _radius),
          played,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ChapterBarPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.marks != marks;
}

/// L'épisode qui vient, à droite de la fiche : son image en 16:9 (une image
/// tirée de l'épisode, que le format d'une affiche rognerait) et son nom.
/// Sans image, la carte garde son texte seul plutôt qu'un cadre vide.
class _NextEpisodeCard extends StatelessWidget {
  const _NextEpisodeCard({required this.title, this.meta, this.stillUrl});

  final String title;
  final String? meta;
  final String? stillUrl;

  static const double _stillWidth = 136;
  static const BorderRadius _radius = BorderRadius.all(Radius.circular(16));

  @override
  Widget build(BuildContext context) {
    final still = stillUrl;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: OnyxChromeTheme.glassCard,
        borderRadius: _radius,
        border: Border.all(color: OnyxChromeTheme.glassBorder),
      ),
      child: Row(
        children: [
          if (still != null && still.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                key: const ValueKey('pause-info-next-still'),
                width: _stillWidth,
                height: _stillWidth * 9 / 16,
                child: AppNetworkImage(
                  url: still,
                  width: _stillWidth,
                  fit: BoxFit.cover,
                  errorWidget: const ColoredBox(
                    color: OnyxChromeTheme.progressTrack,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(child: _nextEpisodeText()),
        ],
      ),
    );
  }

  Widget _nextEpisodeText() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Épisode suivant').toUpperCase(),
          style: const TextStyle(
            color: PauseInfoOverlay._muted,
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: OnyxChromeTheme.title,
            fontSize: AppType.headline,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (meta != null && meta!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            meta!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: PauseInfoOverlay._soft,
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }
}

class _ResumeHint extends StatelessWidget {
  const _ResumeHint({required this.keyLabel});

  final String keyLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: OnyxChromeTheme.iconDisabled),
          ),
          child: Text(
            keyLabel,
            style: const TextStyle(
              color: OnyxChromeTheme.title,
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          tr('pour reprendre la lecture'),
          style: const TextStyle(
            color: PauseInfoOverlay._soft,
            fontSize: AppType.callout,
          ),
        ),
      ],
    );
  }
}
