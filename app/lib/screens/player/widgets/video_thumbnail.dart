import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../playback/native_video_framing.dart';

/// L'image du film rangée dans une vignette qu'elle remplit, sans bandes.
///
/// Une mise à l'échelle et un découpage, rien d'autre : le moteur garde la
/// taille et le cadrage qu'il avait en plein écran, donc rien ne se
/// redimensionne au milieu du mouvement, rien n'est enregistré, et la sortie
/// de la page rend l'image exactement comme elle était. L'autre chemin, un
/// cadrage « couvrir » demandé au moteur le temps de la page, changeait
/// l'image d'un coup au départ et à l'arrivée, et se disait différemment à
/// chaque moteur.
///
/// Le prix : sous un mode qui rogne déjà (« Remplir l'écran »), la vignette
/// rogne ce qu'on voyait, pas le fichier.
@immutable
class VideoThumbnail {
  const VideoThumbnail({
    required this.frame,
    required this.picture,
    required this.radius,
  });

  /// La vignette, en pixels de la scène.
  final Rect frame;

  /// La part de la scène que l'image occupe en plein écran, sans ses bandes
  /// noires. Voir [pictureIn].
  final Rect picture;

  /// L'arrondi de la vignette.
  final double radius;

  /// L'image déborde d'un centième : à fleur, l'arrondi des pixels laissait un
  /// filet noir d'un côté.
  static const double _bleed = 1.01;

  /// Le facteur qui fait couvrir [frame] par [picture].
  double get scale => picture.isEmpty
      ? 1
      : _bleed *
          math.max(frame.width / picture.width, frame.height / picture.height);

  /// Ce qu'on voit de la scène à [progress] du chemin : l'écran entier à 0, la
  /// vignette à 1.
  RRect windowAt(double progress, Size stage) => RRect.fromRectAndRadius(
        Rect.lerp(Offset.zero & stage, frame, progress)!,
        Radius.circular(radius * progress),
      );

  /// Le déplacement de la scène à [progress] du chemin. À 0, l'identité : le
  /// départ et l'arrivée ne sautent pas, quel que soit le cadrage.
  Matrix4 transformAt(double progress) {
    final factor = lerpDouble(1, scale, progress)!;
    final center = Offset.lerp(picture.center, frame.center, progress)!;
    return Matrix4.diagonal3Values(factor, factor, 1)
      ..setTranslationRaw(
        center.dx - picture.center.dx * factor,
        center.dy - picture.center.dy * factor,
        0,
      );
  }

  /// La part d'un écran de [stage] que l'image occupe vraiment, cadrée par
  /// [fit] : sans les bandes que le cadrage laisse, ni celles que le serveur a
  /// mesurées dans le fichier ([activeArea]).
  ///
  /// Tous les moteurs n'appliquent pas [activeArea] : mpv cadre la zone utile,
  /// ExoPlayer, AetherEngine et webOS le cadre entier. Ce qui est commun aux
  /// deux est de l'image chez tous.
  static Rect pictureIn(
    Size stage, {
    required BoxFit fit,
    required double aspectRatio,
    Rect? activeArea,
  }) {
    final screen = Offset.zero & stage;
    if (stage.isEmpty || !aspectRatio.isFinite || aspectRatio <= 0) {
      return screen;
    }
    final area = NativeVideoFraming.usableArea(activeArea) ??
        NativeVideoFraming.wholeFrame;
    Rect shown(Rect frame) => Rect.fromLTWH(
          frame.left + area.left * frame.width,
          frame.top + area.top * frame.height,
          area.width * frame.width,
          area.height * frame.height,
        ).intersect(screen);

    final cropped = shown(NativeVideoFraming.frameRect(
      fit,
      aspectRatio,
      stage,
      activeArea: activeArea,
    ));
    final whole =
        shown(NativeVideoFraming.frameRect(fit, aspectRatio, stage));
    final picture = cropped.intersect(whole);
    return picture.isEmpty ? screen : picture;
  }
}
