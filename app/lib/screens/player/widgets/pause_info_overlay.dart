import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../widgets/global/app_network_image.dart';
import '../pause_info_content.dart';
import 'onyx/onyx_chrome_theme.dart';
import 'pause_clock.dart';
import 'pause_info_footer.dart';
import 'pause_info_layout.dart';
import 'pause_info_sheet.dart';
import 'pause_info_veil.dart';

/// L'écran « Vous regardez » posé sur un titre laissé en pause (ADR-0137),
/// dans son dessin du 2026-12-01 : un voile léger, l'heure en grand en haut à
/// gauche de l'image, la fiche en bas à gauche, « En pause » en haut à droite,
/// l'épisode suivant en bas à droite, et la barre du temps avec ses chapitres.
/// Voir
/// `docs/adr/2026-12-01-fytroz-pause-l-heure-decoupee-dans-l-image.md`.
///
/// Tout se place sur l'image affichée, pas sur la fenêtre : c'est
/// [PauseInfoLayout] qui le calcule.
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
    required this.pictureIn,
    this.clock = DateTime.now,
  });

  final PauseInfoContent content;
  final bool visible;

  /// Sur un téléviseur, OK relance la lecture ; ailleurs, Espace.
  final bool isTv;

  /// Où est l'image dans une fenêtre de cette taille, ses bandes exclues.
  final Rect Function(Size window) pictureIn;

  /// L'heure qu'il est. Injectable : un test n'attend pas la minute suivante.
  final DateTime Function() clock;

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
    // Le texte agrandi par le système est compté dans l'échelle de tout
    // l'écran : laissé aux seuls textes, il les sortait de leur place.
    final textScale =
        MediaQuery.textScalerOf(context).scale(AppType.headline) /
            AppType.headline;
    return IgnorePointer(
      child: AnimatedOpacity(
        key: const ValueKey('pause-info'),
        opacity: widget.visible ? 1 : 0,
        duration: AppMotion.fade(context, AppMotion.emphasis),
        curve: AppMotion.curve,
        child: MediaQuery.withNoTextScaling(
          child: LayoutBuilder(builder: (context, constraints) {
            final window = constraints.biggest;
            final picture = widget.pictureIn(window);
            final layout = PauseInfoLayout.of(
              window: window,
              picture: picture,
              blocks: PauseInfoBlocks.of(content),
              textScale: textScale,
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                PauseInfoVeil(picture: picture),
                if (layout.clock case final clock?)
                  Positioned.fromRect(
                    rect: clock,
                    child: PauseClock(
                      key: const ValueKey('pause-info-clock'),
                      time: formatEndClock(0, now: now),
                      size: layout.clockSize,
                    ),
                  ),
                if (layout.body case final body?)
                  Positioned.fromRect(
                    rect: body,
                    child: PauseInfoSheet(content: content, layout: layout),
                  ),
                if (layout.status case final status?)
                  Positioned.fromRect(
                    rect: status,
                    child: _Status(
                      now: now,
                      endClock: content.endClock,
                      lines: layout.statusLines,
                      scale: layout.scale,
                    ),
                  ),
                if (layout.next case final next?)
                  Positioned.fromRect(
                    rect: next,
                    child: _NextEpisodeCard(
                      title: content.nextEpisodeTitle ?? '',
                      meta: content.nextEpisodeMeta,
                      stillUrl: content.nextEpisodeStillUrl,
                      scale: layout.scale,
                    ),
                  ),
                if (layout.footer case final footer?)
                  Positioned.fromRect(
                    rect: footer,
                    child: PauseInfoFooter(
                      content: content,
                      isTv: widget.isTv,
                      scale: layout.scale,
                      showHint: layout.showHint,
                    ),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

/// En haut à droite de l'image : « En pause », la date, et l'heure à laquelle
/// le titre finirait si la lecture reprenait maintenant.
class _Status extends StatelessWidget {
  const _Status({
    required this.now,
    required this.endClock,
    required this.lines,
    required this.scale,
  });

  final DateTime now;
  final String? endClock;
  final int lines;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final line = PauseInfoText.line.style(
      scale,
      color: OnyxChromeTheme.icon,
      weight: FontWeight.w500,
    );
    return FittedBox(
      key: const ValueKey('pause-info-status'),
      fit: BoxFit.scaleDown,
      alignment: Alignment.topRight,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.pause_rounded,
                size: 18 * scale,
                color: OnyxChromeTheme.icon,
              ),
              SizedBox(width: 8 * scale),
              Text(
                tr('En pause').toUpperCase(),
                style: PauseInfoText.eyebrow.style(
                  scale,
                  color: OnyxChromeTheme.icon,
                  weight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
            ],
          ),
          if (lines > 1) ...[
            SizedBox(height: PauseInfoMetrics.statusGap * scale),
            Text(LocaleFormats.weekdayDate(now), style: line),
          ],
          if (lines > 2 && endClock != null) ...[
            SizedBox(height: PauseInfoMetrics.statusLineGap * scale),
            Text(
              tr('Fin vers {0}', [endClock!]),
              key: const ValueKey('pause-info-end'),
              style: line,
            ),
          ],
        ],
      ),
    );
  }
}

/// L'épisode qui vient, en bas à droite de l'image : la sienne en 16:9 (une
/// image tirée de l'épisode, que le format d'une affiche rognerait) et son
/// nom. Sans image, la carte garde son texte seul plutôt qu'un cadre vide.
///
/// Son bas est celui de la fiche : un titre court la raccourcit par le haut.
class _NextEpisodeCard extends StatelessWidget {
  const _NextEpisodeCard({
    required this.title,
    required this.meta,
    required this.stillUrl,
    required this.scale,
  });

  final String title;
  final String? meta;
  final String? stillUrl;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomRight,
      child: Container(
        key: const ValueKey('pause-info-next'),
        width: PauseInfoMetrics.nextWidth * scale,
        padding: EdgeInsets.all(PauseInfoMetrics.nextPadding * scale),
        decoration: BoxDecoration(
          // Dense : le voile est léger en bas à droite, et une image claire y
          // laisserait un texte gris sur gris.
          color: OnyxChromeTheme.glassSurface,
          borderRadius: BorderRadius.circular(16 * scale),
          border: Border.all(color: OnyxChromeTheme.glassBorder),
        ),
        child: Row(
          children: [
            if (stillUrl case final still? when still.isNotEmpty) ...[
              _still(still),
              SizedBox(width: 14 * scale),
            ],
            Expanded(child: _text()),
          ],
        ),
      ),
    );
  }

  Widget _still(String url) {
    final width = PauseInfoMetrics.nextStillWidth * scale;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10 * scale),
      child: SizedBox(
        key: const ValueKey('pause-info-next-still'),
        width: width,
        height: width * 9 / 16,
        child: AppNetworkImage(
          url: url,
          width: width,
          fit: BoxFit.cover,
          errorWidget: const ColoredBox(color: OnyxChromeTheme.progressTrack),
        ),
      ),
    );
  }

  Widget _text() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Épisode suivant').toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PauseInfoText.nextLabel.style(
            scale,
            color: OnyxChromeTheme.time,
            weight: FontWeight.w700,
            letterSpacing: 1.4,
          ),
        ),
        SizedBox(height: PauseInfoMetrics.nextLabelGap * scale),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: PauseInfoText.nextTitle.style(
            scale,
            color: OnyxChromeTheme.title,
            weight: FontWeight.w700,
          ),
        ),
        if (meta case final line? when line.isNotEmpty) ...[
          SizedBox(height: PauseInfoMetrics.nextMetaGap * scale),
          Text(
            line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PauseInfoText.eyebrow.style(
              scale,
              color: OnyxChromeTheme.icon,
              weight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }
}
