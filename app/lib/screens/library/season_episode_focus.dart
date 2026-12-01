import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_motion.dart';

/// L'épisode visé à l'ouverture d'une saison, depuis le calendrier : la page
/// défile jusqu'à lui et le met en évidence ([SeasonEpisodeHighlight]).
///
/// Ouvrir la fiche de la série laissait chercher soi-même la saison puis
/// l'épisode annoncé.
class SeasonEpisodeFocus {
  SeasonEpisodeFocus(this.episodeNumber);

  /// Numéro de l'épisode visé dans la saison, ou null pour n'en viser aucun.
  final int? episodeNumber;

  /// Posée sur la tuile de l'épisode visé, pour la retrouver une fois bâtie.
  final GlobalKey targetKey = GlobalKey();

  bool _scheduled = false;
  bool _done = false;

  /// Nombre maximal de bonds d'un écran pour faire bâtir la tuile : une
  /// saison de plusieurs dizaines d'épisodes tient largement dedans.
  static const int _maxJumps = 30;

  bool matches(HomeMediaItem episode) =>
      episodeNumber != null && episode.media.episodeNumber == episodeNumber;

  /// Amène l'épisode visé à l'écran après la prochaine image. Sans effet s'il
  /// n'y en a pas, ou s'il a déjà été montré.
  ///
  /// Une liste paresseuse ne bâtit que les tuiles proches de l'écran : tant
  /// que celle de l'épisode n'existe pas, la page avance d'un écran et
  /// regarde de nouveau, au lieu d'estimer la hauteur d'une tuile.
  void reveal(BuildContext context, ScrollController controller) {
    if (episodeNumber == null || _done || _scheduled) return;
    _scheduled = true;
    _attempt(context, controller, _maxJumps);
  }

  void _attempt(BuildContext context, ScrollController controller, int left) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted || _done) return;
      final target = targetKey.currentContext?.findRenderObject();
      if (target != null && controller.hasClients) {
        _done = true;
        // Un défilement unique à l'ouverture, par le contrôleur de la page :
        // pas `ensureVisible`, qui doublerait celui de dpad au focus
        // (no_parallel_focus_system_test).
        final position = controller.position;
        final offset = RenderAbstractViewport.of(target)
            .getOffsetToReveal(target, 0.3)
            .offset
            .clamp(position.minScrollExtent, position.maxScrollExtent);
        final duration = AppMotion.move(context, AppMotion.emphasis);
        if (duration == Duration.zero) {
          controller.jumpTo(offset);
        } else {
          controller.animateTo(offset, duration: duration, curve: AppMotion.curve);
        }
        return;
      }
      if (!controller.hasClients || left == 0) {
        // Les épisodes ne sont pas encore là : le prochain `reveal` réessaiera.
        _scheduled = false;
        return;
      }
      final position = controller.position;
      if (position.pixels >= position.maxScrollExtent) {
        // Tout est bâti et l'épisode n'y est pas (pas encore dans la saison
        // du serveur) : la page reste en haut.
        _done = true;
        controller.jumpTo(0);
        return;
      }
      controller.jumpTo(math.min(
        position.pixels + position.viewportDimension * 0.8,
        position.maxScrollExtent,
      ));
      SchedulerBinding.instance.scheduleFrame();
      _attempt(context, controller, left - 1);
    });
  }
}

/// La tuile de l'épisode visé : un fond et un contour d'accent discrets, pour
/// la retrouver d'un coup d'œil parmi les autres.
class SeasonEpisodeHighlight extends StatelessWidget {
  const SeasonEpisodeHighlight({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.45)),
      ),
      child: child,
    );
  }
}
