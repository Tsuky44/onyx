import 'package:material_ui/material_ui.dart';

import '../../../../l10n/locale_formats.dart';
import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';

/// Les mots et les couleurs d'une lecture, les mêmes dans la liste et dans la
/// fiche de l'Historique.

/// « Arrêté à 62 % », « Terminé », « Échec » ; null sans durée connue.
String? playOutcomeLabel(PlaybackHistoryEntry entry) {
  final progress = entry.progress;
  return switch (entry.outcome) {
    PlayOutcome.running => tr('En cours'),
    PlayOutcome.failed => tr('Échec'),
    PlayOutcome.finished => tr('Terminé'),
    PlayOutcome.stopped => progress == null
        ? null
        : tr('Arrêté à {0} %', [(progress * 100).round()]),
  };
}

/// « 22:41 à 23:20 », ou « 22:41 » tant que la lecture continue.
String playHours(PlaybackHistoryEntry entry) => entry.active
    ? LocaleFormats.time(entry.startedAt)
    : tr('{0} à {1}', [
        LocaleFormats.time(entry.startedAt),
        LocaleFormats.time(entry.endedAt),
      ]);

/// Comment l'image est passée. Null quand rien ne le dit.
({String label, Color color})? playQuality(PlaybackHistoryEntry entry) {
  if (entry.hasError) {
    return (
      label: entry.outcome == PlayOutcome.failed
          ? tr('Échec de la lecture')
          : tr('Erreur'),
      color: AppColors.error,
    );
  }
  final buffering = entry.bufferingEvents;
  if (buffering == null) return null;
  return buffering == 0
      ? (label: tr('Lecture fluide'), color: AppColors.success)
      : (
          label: trPlural(
              buffering, '{0} mise en tampon', '{0} mises en tampon'),
          color: AppColors.warning,
        );
}

/// Un point de couleur et son mot. Le vert ne colore que le point : une liste
/// de lectures sans souci reste calme, et ce qui ne va pas se voit.
class PlayQualityLabel extends StatelessWidget {
  const PlayQualityLabel(this.quality, {super.key});

  final ({String label, Color color}) quality;

  @override
  Widget build(BuildContext context) {
    final fine = quality.color == AppColors.success;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayQualityDot(quality.color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            quality.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fine ? AppColors.textSecondary : quality.color,
              fontSize: AppType.footnote,
            ),
          ),
        ),
      ],
    );
  }
}

class PlayQualityDot extends StatelessWidget {
  const PlayQualityDot(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

/// Jusqu'où la lecture est allée.
class PlayProgressBar extends StatelessWidget {
  const PlayProgressBar(this.entry, {super.key, this.height = 3});

  final PlaybackHistoryEntry entry;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: LinearProgressIndicator(
        value: entry.outcome == PlayOutcome.finished
            ? 1
            : entry.progress ?? 0,
        minHeight: height,
        backgroundColor: Colors.white.withValues(alpha: 0.12),
        color: entry.outcome == PlayOutcome.failed
            ? AppColors.error
            : AppColors.textPrimary,
      ),
    );
  }
}
