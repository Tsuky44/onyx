import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:onyx_player_apple/onyx_player_apple.dart';

/// Les sous-titres image (PGS, VobSub, DVB), posés là où le disque les place.
///
/// [placementOf] les ramène en fractions de l'image vidéo : ce widget doit
/// donc recouvrir exactement l'image, pas l'écran. Il vit dans le même cadre
/// que la vue native (`NativeVideoFraming`), et suit ainsi le cadrage choisi.
class SubtitleBitmapOverlay extends StatelessWidget {
  const SubtitleBitmapOverlay({
    super.key,
    required this.bitmaps,
    required this.videoSize,
  });

  final ValueListenable<List<OnyxAppleSubtitleBitmap>> bitmaps;

  /// La taille codée de l'image, vide tant qu'elle n'est pas connue.
  final Size videoSize;

  /// Où peindre [bitmap], en fractions de l'image.
  ///
  /// Un film rogné de ses bandes garde des PGS écrits pour 1920×1080 : le
  /// canevas s'aligne alors sur la largeur de l'image et se centre en hauteur,
  /// comme le demande le moteur. Une réplique écrite dans la bande du bas
  /// tomberait hors de l'image, où elle serait coupée : elle remonte juste
  /// assez pour rester entière.
  static Rect placementOf(OnyxAppleSubtitleBitmap bitmap, Size videoSize) {
    var top = bitmap.top;
    var height = bitmap.height;
    if (bitmap.canvasWidth > 0 &&
        bitmap.canvasHeight > 0 &&
        !videoSize.isEmpty) {
      final canvas = (bitmap.canvasHeight / bitmap.canvasWidth) *
          (videoSize.width / videoSize.height);
      top = (1 - canvas) / 2 + top * canvas;
      height *= canvas;
    }
    final lowest = height < 1 ? 1 - height : 0.0;
    return Rect.fromLTWH(
        bitmap.left, top.clamp(0.0, lowest), bitmap.width, height);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<List<OnyxAppleSubtitleBitmap>>(
        valueListenable: bitmaps,
        builder: (context, images, _) {
          if (images.isEmpty) return const SizedBox.shrink();
          return LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;
              return Stack(
                children: [
                  for (final (image, place) in images
                      .map((image) => (image, placementOf(image, videoSize))))
                    Positioned(
                      left: place.left * w,
                      top: place.top * h,
                      width: place.width * w,
                      height: place.height * h,
                      child: Image.memory(
                        image.png,
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
