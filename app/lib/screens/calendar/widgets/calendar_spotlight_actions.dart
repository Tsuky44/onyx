import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../models/episode_navigation.dart';
import '../../../models/media.dart';
import '../../../providers/library_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../library/show_episode_actions.dart';
import '../calendar_entry_launch.dart';

/// Ce que le bandeau propose de regarder en attendant la sortie, d'après ce
/// que la personne a vu de la série.
sealed class SpotlightCatchUp {
  const SpotlightCatchUp();
}

/// Un épisode d'avant la sortie reste à voir : on propose de le lancer.
final class SpotlightResume extends SpotlightCatchUp {
  const SpotlightResume(this.episode);

  final HomeMediaItem episode;

  int get seasonNumber => episode.media.seasonNumber ?? 0;
  int get episodeNumber => episode.media.episodeNumber ?? 0;

  /// Déjà entamé : « Reprendre » plutôt que « Regarder ».
  bool get started => episode.currentPositionSeconds > 0;
}

/// Tout est vu et la sortie ouvre une saison : on propose de revoir la
/// précédente.
final class SpotlightRewatch extends SpotlightCatchUp {
  const SpotlightRewatch(this.seasonNumber);

  final int seasonNumber;
}

/// Choisit l'action du bandeau à partir du point de reprise que donne le
/// serveur (`GET /api/shows/:id/resume`) : l'épisode entamé, sinon le
/// suivant non vu, sinon rien quand tout est vu.
///
/// « Revoir la saison 1 » s'affichait dès qu'une saison 2 arrivait, même
/// quand la saison 1 n'était pas finie. Le serveur décide de ce qui est vu ;
/// l'app ne fait que comparer sa réponse à l'épisode attendu. Null tant que
/// la réponse n'est pas là : un bouton qui change de nom sous le doigt
/// serait pire que pas de bouton.
SpotlightCatchUp? spotlightCatchUpFor(
  CalendarEntry entry,
  ShowResumeResponse? resume,
) {
  if (entry.kind != CalendarEntryKind.show || entry.mediaId == null) {
    return null;
  }
  if (resume == null) return null;
  final upcomingSeason = entry.seasonNumber ?? 0;
  final upcomingEpisode = entry.episodeNumber ?? 0;
  final episode = resume.hasEpisode ? resume.episode : null;
  if (episode != null) {
    final season = episode.media.seasonNumber ?? 0;
    final number = episode.media.episodeNumber ?? 0;
    final before = season < upcomingSeason ||
        (season == upcomingSeason && number < upcomingEpisode);
    return before && episode.isAvailable ? SpotlightResume(episode) : null;
  }
  // Tout est vu. Revoir la saison d'avant n'a de sens qu'à l'ouverture
  // d'une nouvelle saison, pas au milieu de celle qu'on suit.
  final opensSeason = upcomingEpisode <= 1 || entry.episodeType == 'premiere';
  if (upcomingSeason > 1 && opensSeason) {
    return SpotlightRewatch(upcomingSeason - 1);
  }
  return null;
}

/// Boutons du bandeau « Prochaine sortie » : lecture si la sortie est déjà
/// là, sinon l'épisode à rattraper (ou la saison à revoir) et la fiche.
class ProgramSpotlightActions extends StatefulWidget {
  const ProgramSpotlightActions({super.key, required this.entry});

  final CalendarEntry entry;

  @override
  State<ProgramSpotlightActions> createState() =>
      _ProgramSpotlightActionsState();
}

class _ProgramSpotlightActionsState extends State<ProgramSpotlightActions> {
  ShowResumeResponse? _resume;

  @override
  void initState() {
    super.initState();
    _loadResume();
  }

  @override
  void didUpdateWidget(covariant ProgramSpotlightActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.mediaId != widget.entry.mediaId) {
      _resume = null;
      _loadResume();
    }
  }

  /// La réponse en cache s'affiche tout de suite (la fiche de la série l'a
  /// souvent déjà demandée), puis on relit le serveur : la reprise a pu
  /// avancer depuis, sur cet appareil ou un autre.
  Future<void> _loadResume() async {
    final entry = widget.entry;
    final mediaId = entry.mediaId;
    if (entry.ready ||
        entry.kind != CalendarEntryKind.show ||
        mediaId == null) {
      return;
    }
    final library = Provider.of<LibraryProvider?>(context, listen: false);
    if (library == null) return;
    // Appelé depuis initState et didUpdateWidget, donc avant le build :
    // une simple affectation suffit.
    _resume = library.cachedResume(mediaId) ?? _resume;
    final fresh = await library.loadResume(mediaId);
    if (!mounted || fresh == null || widget.entry.mediaId != mediaId) return;
    setState(() => _resume = fresh);
  }

  Future<void> _playResume(HomeMediaItem episode) async {
    await playShowEpisode(
      context,
      episode,
      siblings: const [],
      seasonNumber: episode.media.seasonNumber,
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final buttons = <Widget>[];
    if (entry.ready) {
      buttons
        ..add(_SpotlightButton(
          icon: AppIcons.play,
          label: tr('Lecture'),
          primary: true,
          onPressed: () => playCalendarEntry(context, entry),
        ))
        ..add(_SpotlightButton(
          icon: AppIcons.info,
          label: tr('Voir la fiche'),
          primary: false,
          onPressed: () => openCalendarEntry(context, entry),
        ));
    } else {
      final catchUp = spotlightCatchUpFor(entry, _resume);
      if (catchUp is SpotlightResume) {
        buttons.add(_SpotlightButton(
          icon: AppIcons.play,
          label: catchUp.started
              ? tr('Reprendre S{0} · É{1}', [
                  catchUp.seasonNumber,
                  catchUp.episodeNumber,
                ])
              : tr('Regarder S{0} · É{1}', [
                  catchUp.seasonNumber,
                  catchUp.episodeNumber,
                ]),
          primary: true,
          onPressed: () => _playResume(catchUp.episode),
        ));
      }
      buttons.add(_SpotlightButton(
        icon: AppIcons.info,
        label: tr('Voir la fiche'),
        primary: catchUp is! SpotlightResume,
        onPressed: () => openCalendarEntry(context, entry),
      ));
      if (catchUp is SpotlightRewatch) {
        buttons.add(_SpotlightButton(
          icon: AppIcons.play,
          label: tr('Revoir la saison {0}', [catchUp.seasonNumber]),
          primary: false,
          onPressed: () => openCalendarRewatchSeason(context, entry),
        ));
      }
    }
    return Wrap(spacing: 10, runSpacing: 8, children: buttons);
  }
}

class _SpotlightButton extends StatelessWidget {
  const _SpotlightButton({
    required this.icon,
    required this.label,
    required this.primary,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: primary
            ? AppColors.textPrimary
            : Colors.white.withValues(alpha: 0.1),
        shape: StadiumBorder(
          side: BorderSide(
            color: primary ? Colors.transparent : AppColors.glassBorder,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: primary ? AppColors.background : AppColors.textPrimary,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w700,
                    color:
                        primary ? AppColors.background : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
