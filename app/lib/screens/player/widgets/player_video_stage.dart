import 'package:material_ui/material_ui.dart';

import '../../../theme/app_motion.dart';
import '../../../utils/app_platform.dart';
import 'video_thumbnail.dart';

/// L'image du film, qui cède la place à une page de fin sans jamais cesser
/// d'être visible.
///
/// Deux façons de la céder. Devant une carte de fin, elle rétrécit à gauche
/// telle quelle ([scale]). Devant l'épisode suivant, elle se range dans une
/// vignette qu'elle remplit ([thumbnail]).
///
/// The video shrinks into a corner while the end-of-season card is up, so the
/// credits stay watchable — the card never hides what is still playing.
/// Scaling instead of resizing keeps the media_kit texture at one size, which
/// avoids a reallocation hitch mid-animation.
class PlayerVideoStage extends StatefulWidget {
  const PlayerVideoStage({
    super.key,
    required this.scale,
    required this.child,
    this.thumbnail,
  });

  /// How much of the screen the video keeps: 1 at full size.
  final double scale;

  /// La vignette où l'image se range, ou nul à pleine taille.
  final VideoThumbnail? thumbnail;
  final Widget child;

  /// L'arrondi de l'image rétrécie, tel qu'on le voit à l'écran.
  static const double shrunkRadius = 16;

  /// La marge posée autour de l'image avant qu'elle ne rétrécisse, en points
  /// de l'image à pleine taille.
  static const double _shrunkPadding = 26;

  @override
  State<PlayerVideoStage> createState() => _PlayerVideoStageState();
}

class _PlayerVideoStageState extends State<PlayerVideoStage>
    with SingleTickerProviderStateMixin {
  static const Duration _duration = Duration(milliseconds: 320);

  late final AnimationController _toThumbnail;
  late final CurvedAnimation _progress;

  /// La dernière vignette, gardée pendant le retour à pleine taille : l'image
  /// revient d'où elle était.
  VideoThumbnail? _thumbnail;

  @override
  void initState() {
    super.initState();
    _thumbnail = widget.thumbnail;
    _toThumbnail = AnimationController(
      vsync: this,
      duration: _duration,
      value: widget.thumbnail == null ? 0 : 1,
    );
    _progress = CurvedAnimation(
      parent: _toThumbnail,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOutCubic.flipped,
    );
  }

  @override
  void didUpdateWidget(PlayerVideoStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final thumbnail = widget.thumbnail;
    // Reprise telle quelle tant qu'elle est là : une fenêtre qu'on retaille la
    // déplace sans animation, comme le trou de la page.
    if (thumbnail != null) _thumbnail = thumbnail;
    if ((thumbnail == null) == (oldWidget.thumbnail == null)) return;
    _toThumbnail.duration = AppMotion.move(context, _duration);
    if (thumbnail == null) {
      _toThumbnail.reverse();
    } else {
      _toThumbnail.forward();
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _toThumbnail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _progress,
        child: _cardScaled(),
        builder: (context, child) {
          // Les deux enveloppes restent dans l'arbre à pleine taille, sans
          // rien y faire : les retirer détacherait la vue native du film et
          // la rattacherait, soit un éclair noir.
          final progress = _progress.value;
          final thumbnail = progress > 0 ? _thumbnail : null;
          return ClipRRect(
            clipper: _ThumbnailClipper(thumbnail, progress),
            clipBehavior: thumbnail == null ? Clip.none : Clip.antiAlias,
            child: Transform(
              transform:
                  thumbnail?.transformAt(progress) ?? Matrix4.identity(),
              child: child,
            ),
          );
        },
      ),
    );
  }

  /// L'image rétrécie devant une carte de fin.
  Widget _cardScaled() {
    final scale = widget.scale;
    // Corner radius of the shrunk video, pre-divided by the scale so it looks
    // like 16pt on screen. Zero at full size, where rounding would just crop.
    final cornerRadius =
        scale < 1 ? PlayerVideoStage.shrunkRadius / scale : 0.0;
    return AnimatedScale(
      scale: scale,
      alignment: Alignment.centerLeft,
      duration: _duration,
      curve: Curves.easeOutCubic,
      child: AnimatedPadding(
        padding:
            EdgeInsets.all(scale < 1 ? PlayerVideoStage._shrunkPadding : 0),
        duration: _duration,
        curve: Curves.easeOutCubic,
        // Radius and shadow are divided by the scale so they read
        // at their intended size once shrunk, instead of being
        // squashed along with the picture.
        child: AnimatedPhysicalModel(
          duration: _duration,
          curve: Curves.easeOutCubic,
          color: AppPlatform.isTizen && scale >= 1
              ? Colors.transparent
              : Colors.black,
          shadowColor: Colors.black,
          elevation: scale < 1 ? 24 / scale : 0,
          borderRadius: BorderRadius.circular(cornerRadius),
          // Only while the card has actually shrunk the picture.
          // At full size the radius is 0, so this clips a
          // rectangle to itself — an antialiased full-screen clip
          // over every decoded frame, for nothing. It is free to
          // skip on a desktop GPU and it is not free on a stick.
          clipBehavior: scale < 1 ? Clip.antiAlias : Clip.none,
          animateColor: false,
          child: SizedBox.expand(child: widget.child),
        ),
      ),
    );
  }
}

/// Découpe la scène à la vignette : c'est ce qui retire les bandes noires, et
/// l'image qui dépasse.
class _ThumbnailClipper extends CustomClipper<RRect> {
  const _ThumbnailClipper(this.thumbnail, this.progress);

  final VideoThumbnail? thumbnail;
  final double progress;

  @override
  RRect getClip(Size size) =>
      thumbnail?.windowAt(progress, size) ??
      RRect.fromRectAndRadius(Offset.zero & size, Radius.zero);

  /// Dit aussi à la fenêtre de mpv (`MpvWindowHost`) ce qui se voit d'elle.
  @override
  Rect getApproximateClipRect(Size size) => getClip(size).outerRect;

  @override
  bool shouldReclip(_ThumbnailClipper oldClipper) =>
      oldClipper.progress != progress ||
      oldClipper.thumbnail?.frame != thumbnail?.frame ||
      oldClipper.thumbnail?.radius != thumbnail?.radius;
}
