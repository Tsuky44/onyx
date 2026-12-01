import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_motion.dart';
import '../hooks/use_intro_skip_fade.dart';
import '../playback/native_video_framing.dart';
import '../playback/skip_arrival.dart';
import 'onyx/onyx_skip_intro_strip.dart';

/// L'image d'arrivée d'un saut d'intro, qui sort de la pastille et s'ouvre
/// sur tout l'écran, y tient le temps que la lecture se pose dessous, puis
/// s'efface sur elle. Voir
/// `docs/adr/2026-12-01-fytroz-l-image-d-arrivee-sort-de-la-pastille.md`.
///
/// Elle ne décide de rien : [fade] dit quand s'ouvrir et quand s'effacer, et
/// ne laisse partir le saut qu'une fois l'écran couvert. Elle se pose à la
/// place exacte de l'image du film ([fit], [aspectRatio], [activeArea]), pour
/// que rien ne bouge quand elle lui rend l'écran.
///
/// En mode léger, où rien de géométrique ne s'anime, elle apparaît en fondu à
/// sa place finale. Sans image, elle ne dessine rien.
class SkipArrivalFlight extends StatefulWidget {
  const SkipArrivalFlight({
    super.key,
    required this.fade,
    required this.arrival,
    required this.fit,
    required this.aspectRatio,
    this.activeArea,
  });

  final IntroSkipFade fade;
  final SkipArrival? arrival;

  /// Le cadrage que le moteur applique à l'image du film.
  final BoxFit fit;
  final double aspectRatio;

  /// La zone utile que le moteur cadre, s'il le fait. Voir
  /// [NativeVideoFraming.frameRect].
  final Rect? activeArea;

  @override
  State<SkipArrivalFlight> createState() => _SkipArrivalFlightState();
}

class _SkipArrivalFlightState extends State<SkipArrivalFlight>
    with TickerProviderStateMixin {
  // Créés à l'ouverture de l'écran, pas à leur premier usage : un saut sans
  // image d'arrivée ne s'en sert jamais, et les créer en les libérant
  // demanderait une horloge à un écran déjà démonté.

  /// De la pastille à l'écran, ou de rien à l'image en mode léger.
  late final AnimationController _open;

  /// À 1 tant que l'image tient l'écran ; descend quand elle le rend.
  late final AnimationController _shown;

  /// Sa propre poignée sur l'image : celle de [SkipArrival] peut être libérée
  /// pendant que celle-ci s'efface encore.
  ui.Image? _image;

  /// La place de l'image dans la pastille, dans les coordonnées de ce widget.
  /// Nul : pas de trajet, l'image apparaît à sa place finale.
  Rect? _from;

  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _open = AnimationController(vsync: this);
    _shown = AnimationController(vsync: this, value: 1);
    widget.fade.arrival.addListener(_follow);
  }

  @override
  void didUpdateWidget(SkipArrivalFlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fade == oldWidget.fade) return;
    oldWidget.fade.arrival.removeListener(_follow);
    widget.fade.arrival.addListener(_follow);
  }

  void _follow() {
    if (!mounted) return;
    final arrival = widget.fade.arrival.value;
    final target = arrival.target;
    if (target == null) {
      _leave(arrival.over);
      return;
    }
    final image = widget.arrival?.imageAt(target);
    if (image == null) return;
    final from = AppMotion.reduced(context) ? null : _originHere();
    _image?.dispose();
    setState(() {
      _image = image.clone();
      _from = from;
      _leaving = false;
    });
    _shown.value = 1;
    _open
      ..duration = arrival.over
      ..forward(from: 0);
  }

  /// Où la pastille montre l'image, ramené aux coordonnées de ce widget.
  Rect? _originHere() {
    final global = widget.arrival?.origin();
    final box = context.findRenderObject();
    if (global == null || box is! RenderBox || !box.hasSize) return null;
    return Rect.fromPoints(
      box.globalToLocal(global.topLeft),
      box.globalToLocal(global.bottomRight),
    );
  }

  void _leave(Duration over) {
    if (_image == null) return;
    if (over == Duration.zero) {
      _clear();
      return;
    }
    // Interrompue en plein trajet, elle s'efface d'où elle est.
    _open.stop();
    setState(() => _leaving = true);
    _shown.animateTo(0, duration: over).then((_) {
      if (mounted && _leaving) _clear();
    });
  }

  void _clear() {
    _open.stop();
    _image?.dispose();
    setState(() {
      _image = null;
      _from = null;
      _leaving = false;
    });
  }

  @override
  void dispose() {
    widget.fade.arrival.removeListener(_follow);
    _open.dispose();
    _shown.dispose();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return IgnorePointer(
      child: SizedBox.expand(
        child: image == null
            ? null
            : LayoutBuilder(
                builder: (context, constraints) => AnimatedBuilder(
                  animation: Listenable.merge([_open, _shown]),
                  builder: (context, _) =>
                      _paint(image, constraints.biggest),
                ),
              ),
      ),
    );
  }

  Widget _paint(ui.Image image, Size box) {
    final screen = Offset.zero & box;
    // La place de l'image du film : celle où l'image d'arrivée finit.
    final frame = NativeVideoFraming.frameRect(
      widget.fit,
      widget.aspectRatio,
      box,
      activeArea: widget.activeArea,
    );
    final from = _from;
    final shown = AppMotion.revealFade.transform(_shown.value);

    if (from == null) {
      // Pas de trajet : un fondu à la place de l'image du film, dont les
      // bandes noires restent les siennes.
      return _picture(
        image,
        screen,
        frame,
        opacity: AppMotion.revealFade.transform(_open.value) * shown,
      );
    }

    final t = AppMotion.curve.transform(_open.value);
    final window = Rect.lerp(from, screen, t)!;
    final picture = Rect.lerp(_covering(from), frame, t)!;
    // Ouverte en grand, elle rend l'écran sans son fond noir : les bandes
    // qu'il couvrait sont celles de la vidéo, et deux aplats qui s'effacent
    // l'un sur l'autre assombriraient l'image au milieu du fondu.
    final backed = !(_leaving && _open.value >= 1);
    return _picture(
      image,
      window,
      picture,
      opacity: shown,
      radius: SkipIntroStripWindow.frameRadius * (1 - t),
      backed: backed,
    );
  }

  /// [picture] découpée à [window], toutes deux dans les coordonnées de ce
  /// widget.
  Widget _picture(
    ui.Image image,
    Rect window,
    Rect picture, {
    required double opacity,
    double radius = 0,
    bool backed = false,
  }) {
    return Stack(
      children: [
        Positioned.fromRect(
          rect: window,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            clipBehavior: radius > 0 ? Clip.antiAlias : Clip.hardEdge,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (backed)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: opacity),
                    ),
                  ),
                Positioned.fromRect(
                  rect: picture.shift(-window.topLeft),
                  child: RawImage(
                    key: const ValueKey('skip-arrival-flight'),
                    image: image,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                    opacity: AlwaysStoppedAnimation<double>(opacity),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// La place de l'image entière quand elle remplit [box], centrée : ce que
  /// la case de la pastille en montre.
  Rect _covering(Rect box) {
    final size = NativeVideoFraming.framedSize(
      BoxFit.cover,
      widget.aspectRatio,
      box.size,
    );
    return Rect.fromCenter(
      center: box.center,
      width: size.width,
      height: size.height,
    );
  }
}
