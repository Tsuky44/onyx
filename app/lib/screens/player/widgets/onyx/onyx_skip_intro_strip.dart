import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_motion.dart';
import '../../playback/timeline_previews.dart';
import 'onyx_chrome_theme.dart';

/// Les images que la pastille « Passer l'intro » fait défiler pendant son
/// compte à rebours : de l'image où l'on est à celle où le saut arrive. Voir
/// `docs/adr/2026-12-01-fytroz-passer-l-intro-en-pellicule.md`.
///
/// Ce sont les images de la barre de lecture ([TimelinePreviews]), demandées
/// d'avance. Rien de neuf n'est demandé au serveur.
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
    // L'arrivée d'abord : c'est elle qui s'ouvre en plein écran, et la seule
    // qu'on regrette si le compte à rebours finit avant le chargement.
    previews.prefetch([last, ...indices]);
    return SkipIntroStrip._(previews, indices);
  }

  int get arrival => indices.last;

  /// L'image d'arrivée, si elle est chargée.
  ImageProvider? get arrivalImage =>
      previews.hasExact(arrival) ? previews.imageFor(arrival) : null;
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
  static const double frameRadius = 6;

  /// Lent au départ, vite au milieu, posé à l'arrivée : l'allure d'une avance
  /// rapide. Pas [AppMotion.curve] : ce n'est pas une transition, c'est le
  /// trajet du compte à rebours lui-même.
  static const Curve _travel = Cubic(0.55, 0, 0.2, 1);

  /// Où tombe l'image d'arrivée dans la fenêtre, une fois le défilement fini.
  static Rect get arrivalRect => Rect.fromLTWH(
        (size.width - frame.width) / 2,
        0,
        frame.width,
        frame.height,
      );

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
      borderRadius: BorderRadius.circular(SkipIntroStripWindow.frameRadius),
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

/// L'image d'arrivée qui s'ouvre de la pastille jusqu'au plein écran, tient
/// un instant, puis s'efface sur le film : le saut se voit arriver au lieu de
/// couper.
///
/// Posée sur l'`Overlay`, elle survit à la pastille, que le lecteur retire à
/// l'instant du saut. Elle ne prend aucun geste et se retire seule.
abstract final class SkipIntroArrival {
  /// [from] est la place de l'image dans la pastille, dans les coordonnées de
  /// l'`Overlay` le plus proche de [context]. Rien sous « réduire les
  /// animations » : le saut coupe, comme avant.
  static void play(
    BuildContext context, {
    required ImageProvider image,
    required Rect from,
  }) {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    final expand = AppMotion.move(context, AppMotion.reveal);
    if (expand == Duration.zero) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _Arrival(
        image: image,
        from: from,
        expand: expand,
        onDone: () {
          entry.remove();
          entry.dispose();
        },
      ),
    );
    overlay.insert(entry);
  }

  /// La place de [context] dans l'`Overlay` le plus proche, ou celle de
  /// [within], un rectangle pris dans ses propres coordonnées.
  static Rect? rectOf(BuildContext context, {Rect? within}) {
    final box = context.findRenderObject();
    final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
    if (box is! RenderBox || overlay is! RenderBox || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(overlay),
      within ?? (Offset.zero & box.size),
    );
  }
}

class _Arrival extends StatefulWidget {
  const _Arrival({
    required this.image,
    required this.from,
    required this.expand,
    required this.onDone,
  });

  final ImageProvider image;
  final Rect from;
  final Duration expand;
  final VoidCallback onDone;

  @override
  State<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends State<_Arrival>
    with SingleTickerProviderStateMixin {
  // L'image tient le plein écran le temps que le saut se pose dessous, puis
  // s'efface : trois temps sur une seule horloge.
  static const Duration _hold = AppMotion.emphasis;
  static const Duration _fade = AppMotion.standard;

  late final Duration _total = widget.expand + _hold + _fade;
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: _total)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone();
        })
        ..forward();

  late final Animation<double> _open = CurvedAnimation(
    parent: _clock,
    curve: Interval(
      0,
      widget.expand.inMicroseconds / _total.inMicroseconds,
      curve: AppMotion.curve,
    ),
  );
  late final Animation<double> _out = CurvedAnimation(
    parent: _clock,
    curve: Interval(
      1 - _fade.inMicroseconds / _total.inMicroseconds,
      1,
      curve: AppMotion.curve,
    ),
  );

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final screen = Offset.zero & constraints.biggest;
          return AnimatedBuilder(
            animation: _clock,
            builder: (context, child) {
              final rect = Rect.lerp(widget.from, screen, _open.value)!;
              final radius = SkipIntroStripWindow.frameRadius * (1 - _open.value);
              return Stack(
                children: [
                  Positioned.fromRect(
                    rect: rect,
                    child: Opacity(
                      opacity: 1 - _out.value,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: child,
                      ),
                    ),
                  ),
                ],
              );
            },
            child: Image(
              key: const ValueKey('skip-intro-arrival'),
              image: widget.image,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              // Une image de la barre de lecture, étirée sur tout l'écran le
              // temps d'un saut : lissée plutôt que crénelée.
              filterQuality: FilterQuality.medium,
            ),
          );
        },
      ),
    );
  }
}
