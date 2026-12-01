import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../widgets/global/app_network_image.dart';
import '../pause_info_content.dart';
import 'onyx/onyx_chrome_theme.dart';
import 'pause_clock.dart';
import 'pause_info_layout.dart';

/// La fiche de l'écran de pause, en bas à gauche de l'image, de haut en bas :
/// l'heure, le logo, la saison et l'épisode, son titre, la ligne de dates et
/// de genres, puis le résumé.
///
/// Elle ne décide de rien : [PauseInfoLayout] lui dit les blocs qui tiennent,
/// leurs lignes et l'échelle. Posée sur le bas de [PauseInfoLayout.body], un
/// résumé court la laisse descendre jusqu'à lui.
class PauseInfoSheet extends StatelessWidget {
  const PauseInfoSheet({
    super.key,
    required this.content,
    required this.layout,
    required this.time,
  });

  final PauseInfoContent content;
  final PauseInfoLayout layout;

  /// « 22:16 ».
  final String time;

  @override
  Widget build(BuildContext context) {
    final scale = layout.scale;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Une police de secours (un titre en japonais) a d'autres lignes que
        // les nôtres : la fiche rapetisse d'un rien plutôt que de sortir de sa
        // place. Avec Manrope, rien ne change d'échelle.
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomLeft,
          child: SizedBox(
            width: constraints.maxWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final slot in layout.slots)
                  Padding(
                    padding: EdgeInsets.only(top: slot.gap),
                    child: _block(slot, scale, constraints.maxWidth),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _block(PauseInfoSlot slot, double scale, double width) =>
      switch (slot.block) {
        PauseInfoBlock.clock => PauseClock(
            key: const ValueKey('pause-info-clock'),
            time: time,
            size: layout.clockSize,
          ),
        PauseInfoBlock.mark => _Mark(
            content: content,
            scale: scale,
            width: math.min(width, PauseInfoMetrics.markMaxWidth * scale),
            height: slot.rect.height,
          ),
        PauseInfoBlock.episodeLine => Text(
            (content.episodeLine ?? '').toUpperCase(),
            key: const ValueKey('pause-info-eyebrow'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PauseInfoText.eyebrow.style(
              scale,
              color: OnyxChromeTheme.icon,
              weight: FontWeight.w700,
              letterSpacing: 2.4,
            ),
          ),
        PauseInfoBlock.title => Text(
            content.title,
            key: const ValueKey('pause-info-title'),
            maxLines: slot.lines,
            overflow: TextOverflow.ellipsis,
            style: PauseInfoText.title.style(
              scale,
              color: OnyxChromeTheme.title,
              weight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
        PauseInfoBlock.meta => _MetaRow(content: content, scale: scale),
        PauseInfoBlock.tagline => Text(
            '« ${content.tagline ?? ''} »',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PauseInfoText.tagline.style(
              scale,
              color: OnyxChromeTheme.title,
              fontStyle: FontStyle.italic,
            ),
          ),
        PauseInfoBlock.overview => Text(
            content.overview ?? '',
            key: const ValueKey('pause-info-overview'),
            maxLines: slot.lines,
            overflow: TextOverflow.ellipsis,
            style: PauseInfoText.overview.style(
              scale,
              color: OnyxChromeTheme.icon,
            ),
          ),
        PauseInfoBlock.credits => _Credits(content: content, scale: scale),
      };
}

/// Le logo-titre TMDB de la série ou du film, celui que le chrome du lecteur
/// affiche déjà. Le nom écrit tient la place tant qu'il charge, et la garde si
/// le titre n'en a pas : l'écran ne saute pas et ne reste jamais vide.
class _Mark extends StatelessWidget {
  const _Mark({
    required this.content,
    required this.scale,
    required this.width,
    required this.height,
  });

  final PauseInfoContent content;
  final double scale;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      content.markName ?? '',
      key: const ValueKey('pause-info-mark-name'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: PauseInfoText.markName.style(
        scale,
        color: OnyxChromeTheme.title,
        weight: FontWeight.w800,
        letterSpacing: -0.6,
      ),
    );
    final logo = content.logoUrl;
    // Sans logo, le nom prend toute la colonne et sa seule hauteur.
    if (logo == null || logo.isEmpty) return name;
    final standIn = Align(alignment: Alignment.bottomLeft, child: name);
    // La largeur est dite : sans elle, l'image peut se réduire à rien.
    return SizedBox(
      key: const ValueKey('pause-info-logo'),
      width: width,
      height: height,
      child: AppNetworkImage(
        url: logo,
        width: width,
        height: height,
        fit: BoxFit.contain,
        alignment: Alignment.bottomLeft,
        fadeInDuration: AppMotion.micro,
        // La même image que le chrome du lecteur et l'en-tête de la fiche :
        // décodée à sa taille, elle est déjà en mémoire.
        decodeAtSourceSize: true,
        placeholder: standIn,
        errorWidget: standIn,
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.content, required this.scale});

  final PauseInfoContent content;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final rating = content.ratingLabel;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (content.meta.isNotEmpty)
          Flexible(
            child: Text(
              content.meta.join('  ·  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PauseInfoText.line.style(
                scale,
                color: OnyxChromeTheme.icon,
                weight: FontWeight.w500,
              ),
            ),
          ),
        if (rating != null) ...[
          SizedBox(width: content.meta.isEmpty ? 0 : 10 * scale),
          Icon(Icons.star_rounded, size: 17 * scale, color: AppColors.rating),
          SizedBox(width: 4 * scale),
          Text(
            rating,
            style: PauseInfoText.line.style(
              scale,
              color: AppColors.rating,
              weight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }
}

/// Le générique d'un film : réalisation et premiers rôles.
class _Credits extends StatelessWidget {
  const _Credits({required this.content, required this.scale});

  final PauseInfoContent content;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final lines = [
      if (content.director case final director?)
        _line(tr('Réalisation'), director),
      if (content.cast case final cast?) _line(tr('Avec'), cast),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, line) in lines.indexed) ...[
          if (index > 0) SizedBox(height: PauseInfoMetrics.creditGap * scale),
          line,
        ],
      ],
    );
  }

  Widget _line(String label, String value) => Text.rich(
        TextSpan(children: [
          TextSpan(
            text: '$label   ',
            style: const TextStyle(color: OnyxChromeTheme.time),
          ),
          TextSpan(text: value),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: PauseInfoText.line.style(scale, color: OnyxChromeTheme.icon),
      );
}
