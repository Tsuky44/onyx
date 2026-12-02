import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_motion.dart';
import '../../playback/timeline_previews.dart';
import 'onyx_chrome_theme.dart';

/// La fenêtre de la pastille « Passer l'intro » pendant son compte à rebours :
/// le passage sauté file en avance rapide, puis la fenêtre se pose sur ce qui
/// vient après. Voir `docs/adr/2026-12-02-fytroz-la-pastille-montre-la-suite.md`
/// et `docs/adr/2026-12-02-fytroz-l-avance-rapide-de-la-pastille.md`.
///
/// L'avance rapide, ce sont les images de la barre de lecture entre la
/// position et la cible ([fastForward]), qui se succèdent sur place au rythme
/// du compte à rebours ([progress]) : lentes au départ, vite au milieu. Elle
/// finit avant lui ([run]) : la dernière seconde montre l'image exacte où le
/// saut dépose la lecture (`SkipArrival`), décodée par le serveur à la seconde
/// et chargée d'avance. C'est elle qui grandit au saut (`SkipArrivalFlight`).
///
/// Le temps qu'elle arrive, la vignette de la barre juste après la cible tient
/// sa place, puis l'image exacte apparaît par-dessus en fondu. Seule l'image
/// exacte sort de la fenêtre : une vignette n'a ni l'instant ni la netteté du
/// film.
class SkipIntroPeekWindow extends StatelessWidget {
  const SkipIntroPeekWindow({
    super.key,
    required this.previews,
    required this.from,
    required this.target,
    required this.progress,
  });

  final TimelinePreviews previews;

  /// Où en était la lecture quand le compte à rebours est parti : le début de
  /// l'avance rapide.
  final Duration from;

  /// Où le saut arrive.
  final Duration target;

  /// Le compte à rebours de la pastille, de 0 à 1. La fenêtre ne tient aucune
  /// horloge : sous le pointeur, l'avance rapide s'arrête avec lui.
  final Animation<double> progress;

  static const Size size = Size(124, 44);

  /// L'arrondi de la fenêtre : l'image le garde en la quittant, puis le perd
  /// en grandissant.
  static const double radius = 8;

  /// Le plus d'images que l'avance rapide fait défiler : au-delà, en quatre
  /// secondes, l'œil n'en voit plus aucune.
  static const int maxFrames = 12;

  /// La part du compte à rebours que dure l'avance rapide. Le reste, la
  /// dernière seconde, montre l'arrivée : on voit où l'on va avant d'y aller.
  static const double run = 0.8;

  /// Lent au départ, vite au milieu, posé à l'arrivée : l'allure d'une avance
  /// rapide. Pas `AppMotion.curve` : ce n'est pas une transition, c'est le
  /// trajet du compte à rebours lui-même.
  static const Curve travel = Cubic(0.55, 0, 0.2, 1);

  /// La vignette de la barre qui suit [target]. Une vignette est l'image clé
  /// d'avant sa seconde : celle de la cible même pouvait encore être l'intro.
  static int? standInIndex(TimelinePreviewManifest? manifest, Duration target) {
    if (manifest == null || !manifest.isUsable) return null;
    final after = (target.inMilliseconds / (manifest.interval * 1000)).ceil() + 1;
    return after.clamp(0, manifest.count - 1);
  }

  /// Les vignettes du passage sauté, de [from] à juste avant [target], dans
  /// l'ordre. Vide quand il n'y a pas de quoi défiler : pas d'images, ou moins
  /// de deux vignettes dans le passage.
  static List<int> fastForward(
    TimelinePreviewManifest? manifest, {
    required Duration from,
    required Duration target,
  }) {
    if (manifest == null || !manifest.isUsable) return const [];
    final first = manifest.indexFor(from);
    // La dernière vignette dont la seconde tombe avant la cible : celle de la
    // cible même est l'affaire de l'image exacte.
    final last = math.min(
      (target.inMilliseconds / (manifest.interval * 1000)).ceil() - 1,
      manifest.count - 1,
    );
    final span = last - first;
    if (span < 1) return const [];
    final count = math.min(maxFrames, span + 1);
    return [
      for (var i = 0; i < count; i++) first + (span * i / (count - 1)).round(),
    ];
  }

  /// L'étape de l'avance rapide à [progress] : un rang dans [frames], ou
  /// `frames` quand la fenêtre montre l'arrivée.
  static int stepAt(int frames, double progress) {
    if (frames == 0 || progress >= run) return frames;
    final done = travel.transform((progress / run).clamp(0.0, 1.0));
    return math.min(frames - 1, (done * frames).floor());
  }

  @override
  Widget build(BuildContext context) {
    // Sous « réduire les animations » et en mode léger, rien ne défile :
    // l'arrivée seule.
    final frames = AppMotion.reduced(context)
        ? const <int>[]
        : fastForward(previews.manifest, from: from, target: target);
    final standIn = standInIndex(previews.manifest, target);
    // Dans l'ordre où elles passent ; comme [TimelinePreviews.request], ne
    // prévient jamais sur-le-champ : sûr pendant la construction.
    previews.prefetch([...frames, if (standIn != null) standIn]);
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
            builder: (context, _) => AnimatedBuilder(
              animation: progress,
              builder: (context, _) =>
                  _pictures(context, frames, standIn, progress.value),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pictures(
    BuildContext context,
    List<int> frames,
    int? standIn,
    double progress,
  ) {
    // Une vignette pas encore là laisse la précédente à l'écran : l'avance
    // rapide saute une image plutôt que de clignoter au noir. Aucune encore
    // là : l'arrivée, comme sans avance rapide.
    var step = stepAt(frames.length, progress);
    while (step >= 0 && step < frames.length && !previews.hasExact(frames[step])) {
      step--;
    }
    if (step < 0) step = frames.length;
    // Toutes posées d'un coup, une seule peinte : chacune est décodée dès son
    // arrivée, et passer à la suivante ne charge rien.
    return IndexedStack(
      index: step,
      sizing: StackFit.expand,
      children: [
        for (final index in frames) _still(index),
        _arrival(context, standIn),
      ],
    );
  }

  Widget _still(int index) {
    final image = previews.hasExact(index) ? previews.imageFor(index) : null;
    if (image == null) return const SizedBox.shrink();
    return Image(
      image: image,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
    );
  }

  Widget _arrival(BuildContext context, int? standIn) {
    final exact = previews.arrival?.imageAt(target.inSeconds);
    final standInImage = standIn != null && previews.hasExact(standIn)
        ? previews.imageFor(standIn)
        : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (standInImage != null)
          Image(
            image: standInImage,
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
