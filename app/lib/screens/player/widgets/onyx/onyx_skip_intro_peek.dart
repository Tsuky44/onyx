import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_motion.dart';
import '../../playback/timeline_previews.dart';
import 'onyx_chrome_theme.dart';

/// La fenêtre de la pastille « Passer l'intro » pendant son compte à rebours :
/// ce qui vient après le passage qu'elle saute. Voir
/// `docs/adr/2026-12-02-fytroz-la-pastille-montre-la-suite.md`.
///
/// C'est l'image exacte où le saut dépose la lecture (`SkipArrival`), décodée
/// par le serveur à la seconde et chargée d'avance. Au saut, elle grandit
/// depuis cette fenêtre jusqu'à devenir l'image du film (`SkipArrivalFlight`).
///
/// Le temps qu'elle arrive, la vignette de la barre de lecture juste après la
/// cible tient sa place, puis l'image exacte apparaît par-dessus en fondu.
/// Seule l'image exacte sort de la fenêtre : une vignette n'a ni l'instant ni
/// la netteté du film.
class SkipIntroPeekWindow extends StatelessWidget {
  const SkipIntroPeekWindow({
    super.key,
    required this.previews,
    required this.target,
  });

  final TimelinePreviews previews;

  /// Où le saut arrive.
  final Duration target;

  static const Size size = Size(124, 44);

  /// L'arrondi de la fenêtre : l'image le garde en la quittant, puis le perd
  /// en grandissant.
  static const double radius = 8;

  /// La vignette de la barre qui suit [target]. Une vignette est l'image clé
  /// d'avant sa seconde : celle de la cible même pouvait encore être l'intro.
  static int? standInIndex(TimelinePreviewManifest? manifest, Duration target) {
    if (manifest == null || !manifest.isUsable) return null;
    final after = (target.inMilliseconds / (manifest.interval * 1000)).ceil() + 1;
    return after.clamp(0, manifest.count - 1);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.fromSize(
        size: size,
        child: ColoredBox(
          color: OnyxChromeTheme.stage,
          // Les images arrivent après la pastille : seule la fenêtre se
          // redessine quand elles sont là.
          child: ListenableBuilder(
            listenable: previews,
            builder: (context, _) => _pictures(context),
          ),
        ),
      ),
    );
  }

  Widget _pictures(BuildContext context) {
    final exact = previews.arrival?.imageAt(target.inSeconds);
    final index = standInIndex(previews.manifest, target);
    // Comme [TimelinePreviews.request], ne prévient jamais sur-le-champ : sûr
    // pendant la construction, et sans effet une fois l'image là.
    if (index != null && exact == null) previews.prefetch([index]);
    final standIn =
        index != null && previews.hasExact(index) ? previews.imageFor(index) : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (standIn != null)
          Image(
            image: standIn,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.low,
          ),
        AnimatedOpacity(
          opacity: exact == null ? 0 : 1,
          duration: AppMotion.fade(context),
          curve: AppMotion.curve,
          child: RawImage(
            key: const ValueKey('skip-intro-arrival-frame'),
            image: exact,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
          ),
        ),
      ],
    );
  }
}
