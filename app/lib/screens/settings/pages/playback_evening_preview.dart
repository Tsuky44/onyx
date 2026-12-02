import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/still_watching_settings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../widgets/settings_ui.dart';
import 'playback_still_watching_group.dart' show formatMinuteOfDay;

/// Ce que donnent les réglages de séries, un soir d'épisodes enchaînés.
///
/// Trois interrupteurs et deux nombres ne disent pas, lus séparément, ce qu'il
/// se passera vers minuit : la carte le montre, épisode par épisode — le récap
/// et l'intro lus ou sautés sur la barre de chacun, puis le moment où la
/// question « Vous regardez encore ? » arrive. Elle ne règle rien : elle suit
/// les cartes du dessus.
class PlaybackEveningPreview extends StatelessWidget {
  const PlaybackEveningPreview({
    super.key,
    required this.skipRecap,
    required this.skipIntro,
    required this.stillWatching,
  });

  final bool skipRecap;
  final bool skipIntro;
  final StillWatchingSettings stillWatching;

  /// Sans question, quatre épisodes suffisent à dire « ça continue ».
  static const int _withoutQuestion = 4;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      // Cinq étapes côte à côte ne tiennent pas sur un téléphone, et la
      // carte n'y apprendrait rien que les interrupteurs ne disent déjà.
      if (constraints.maxWidth < SettingsCardRow.minWidth) {
        return const SizedBox.shrink();
      }
      return _buildCard();
    });
  }

  Widget _buildCard() {
    final count =
        stillWatching.enabled ? stillWatching.episodes : _withoutQuestion;
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Votre soirée avec ces réglages'),
            style: const TextStyle(
              fontSize: AppType.callout,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 132,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < count; i++) ...[
                  Expanded(
                    child: _EpisodeStep(
                      title: tr('Épisode {0}', [i + 1]),
                      start: i == 0
                          ? tr('Vous le lancez')
                          : tr('Enchaîné au bout de 5 s'),
                      skipRecap: skipRecap,
                      skipIntro: skipIntro,
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                SizedBox(width: 220, child: _Ending(stillWatching)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EpisodeStep extends StatelessWidget {
  const _EpisodeStep({
    required this.title,
    required this.start,
    required this.skipRecap,
    required this.skipIntro,
  });

  final String title;
  final String start;
  final bool skipRecap;
  final bool skipIntro;

  @override
  Widget build(BuildContext context) {
    final played = AppColors.textPrimary.withValues(alpha: 0.45);
    final skipped = Colors.white.withValues(alpha: 0.08);
    final duration = AppMotion.fade(context, AppMotion.standard);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            alignment: Alignment.bottomLeft,
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  start,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.caption,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Le récap, l'intro, l'épisode, le générique : à peu près dans leurs
        // proportions d'un épisode d'une heure.
        Semantics(
          label: [
            skipRecap ? tr('Récap sauté') : tr('Récap lu'),
            skipIntro ? tr('Intro sautée') : tr('Intro lue'),
          ].join(', '),
          child: SizedBox(
            height: 5,
            child: Row(
              children: [
                _Segment(
                    flex: 9,
                    color: skipRecap ? skipped : played,
                    duration: duration),
                _Segment(
                    flex: 11,
                    color: skipIntro ? skipped : played,
                    duration: duration),
                _Segment(
                    flex: 72,
                    color: AppColors.textPrimary.withValues(alpha: 0.8),
                    duration: duration),
                _Segment(
                    flex: 8,
                    color: AppColors.textPrimary.withValues(alpha: 0.25),
                    duration: duration,
                    last: true),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          [
            skipRecap ? tr('Récap sauté') : tr('Récap lu'),
            skipIntro ? tr('Intro sautée') : tr('Intro lue'),
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: AppType.caption,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.flex,
    required this.color,
    required this.duration,
    this.last = false,
  });

  final int flex;
  final Color color;
  final Duration duration;
  final bool last;

  @override
  Widget build(BuildContext context) => Expanded(
        flex: flex,
        child: Padding(
          padding: EdgeInsets.only(right: last ? 0 : 2),
          child: AnimatedContainer(
            duration: duration,
            curve: AppMotion.curve,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      );
}

/// La fin de la soirée : la question, ou les épisodes qui continuent.
class _Ending extends StatelessWidget {
  const _Ending(this.settings);

  final StillWatchingSettings settings;

  @override
  Widget build(BuildContext context) {
    final String title;
    final String text;
    if (!settings.enabled) {
      title = tr('Pas de question');
      text = tr('Les épisodes s’enchaînent jusqu’à la fin de la saison.');
    } else {
      title = tr('« Vous regardez encore ? »');
      text = settings.allDay
          ? tr('Posée après {0} épisodes sans intervention, à toute heure.',
              [settings.episodes])
          : tr(
              'Posée après {0} épisodes sans intervention, entre {1} et {2}.', [
              settings.episodes,
              formatMinuteOfDay(settings.fromMinute),
              formatMinuteOfDay(settings.untilMinute),
            ]);
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            text,
            style: const TextStyle(
              fontSize: AppType.footnote,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
