import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../playback/timeline_previews.dart';
import 'onyx_chrome_theme.dart';

/// Les images que la pastille « Passer l'intro » fait défiler pendant son
/// compte à rebours : de l'image où l'on est à celle où le saut arrive. Voir
/// `docs/adr/2026-12-01-fytroz-passer-l-intro-en-pellicule.md`.
///
/// Ce sont les images de la barre de lecture ([TimelinePreviews]), demandées
/// d'avance. Rien de neuf n'est demandé au serveur.
///
/// Elles restent à la taille de la pastille. Une image de la barre n'est pas
/// celle où la lecture arrive : c'est une image clé, jusqu'à plusieurs secondes
/// à côté de la cible, en quelques centaines de pixels, et sans le cadrage du
/// film. Agrandie sur la vidéo au moment du saut, elle montrait un autre plan.
@immutable
class SkipIntroStrip {
  const SkipIntroStrip._(this.previews, this.indices);

  final TimelinePreviews previews;

  /// Les images, dans l'ordre du défilement. La dernière est l'arrivée.
  final List<int> indices;

  /// Le plus d'images qu'une pastille fait défiler : au-delà, cinq secondes
  /// ne laissent plus en voir aucune.
  static const int maxFrames = 8;

  /// Les images entre [from] et [to], ou nul quand il n'y a pas de quoi
  /// défiler : pas d'images pour ce fichier, ou un passage si court qu'il
  /// tient en moins de trois.
  static SkipIntroStrip? between(
    TimelinePreviews? previews, {
    required Duration from,
    required Duration to,
  }) {
    final manifest = previews?.manifest;
    if (previews == null || manifest == null) return null;
    final first = manifest.indexFor(from);
    final last = manifest.indexFor(to);
    final span = last - first;
    if (span < 2) return null;
    final count = math.min(maxFrames, span + 1);
    final indices = <int>[
      for (var i = 0; i < count; i++)
        first + (span * i / (count - 1)).round(),
    ];
    // L'arrivée d'abord : c'est sur elle que la pellicule se pose, et la seule
    // qu'on regrette si le compte à rebours finit avant le chargement.
    previews.prefetch([last, ...indices]);
    return SkipIntroStrip._(previews, indices);
  }
}

/// La fenêtre de la pastille : les images de [strip] y filent vers la gauche,
/// de plus en plus vite, puis se posent sur l'arrivée quand [progress]
/// atteint 1. Elle ne tient aucune horloge : c'est le compte à rebours de la
/// pastille qui l'entraîne, et qui l'arrête sous le pointeur.
class SkipIntroStripWindow extends StatelessWidget {
  const SkipIntroStripWindow({
    super.key,
    required this.strip,
    required this.progress,
  });

  final SkipIntroStrip strip;
  final Animation<double> progress;

  static const Size size = Size(124, 44);
  static const Size frame = Size(78, 44);
  static const double _gap = 4;
  static const double _frameRadius = 6;

  /// Lent au départ, vite au milieu, posé à l'arrivée : l'allure d'une avance
  /// rapide. Pas `AppMotion.curve` : ce n'est pas une transition, c'est le
  /// trajet du compte à rebours lui-même.
  static const Curve _travel = Cubic(0.55, 0, 0.2, 1);

  @override
  Widget build(BuildContext context) {
    final rest = (size.width - frame.width) / 2;
    final travel = (strip.indices.length - 1) * (frame.width + _gap);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.fromSize(
        size: size,
        child: ColoredBox(
          color: OnyxChromeTheme.stage,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              AnimatedBuilder(
                animation: progress,
                builder: (context, child) => Positioned(
                  left: rest - travel * _travel.transform(progress.value),
                  top: 0,
                  child: child!,
                ),
                // Les images arrivent une à une : la rangée se redessine à
                // chacune, pas à chaque battement du défilement.
                child: ListenableBuilder(
                  listenable: strip.previews,
                  builder: (context, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < strip.indices.length; i++) ...[
                        if (i > 0) const SizedBox(width: _gap),
                        _Frame(strip: strip, index: strip.indices[i]),
                      ],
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
}

class _Frame extends StatelessWidget {
  const _Frame({required this.strip, required this.index});

  final SkipIntroStrip strip;
  final int index;

  @override
  Widget build(BuildContext context) {
    final image =
        strip.previews.hasExact(index) ? strip.previews.imageFor(index) : null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(SkipIntroStripWindow._frameRadius),
      child: SizedBox.fromSize(
        size: SkipIntroStripWindow.frame,
        // Une image pas encore là laisse une case sombre : la pellicule
        // défile quand même, et la case se remplit en route.
        child: image == null
            ? const ColoredBox(color: OnyxChromeTheme.glassCard)
            : Image(
                image: image,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
              ),
      ),
    );
  }
}
