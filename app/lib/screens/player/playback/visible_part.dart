import 'package:flutter/widgets.dart';

/// En dessous, une différence n'est qu'un arrondi de mise en page.
const double _tolerance = 0.5;

/// Ce qui se voit de [box], dans ses propres coordonnées, une fois passés les
/// découpages de ses parents. Nul quand elle se voit entière, ou plus du tout :
/// rien à découper dans les deux cas.
///
/// Pour une surface que Flutter ne peint pas. La fenêtre de mpv (ADR-0061)
/// ignore les découpages de l'arbre : sans ceci, l'image rangée dans la
/// vignette de l'épisode suivant débordait de l'app, sur le bureau.
Rect? visiblePartOf(RenderBox box) {
  final whole = Offset.zero & box.size;
  var visible = whole;
  RenderObject child = box;
  for (var parent = child.parent; parent != null; parent = parent.parent) {
    final clip = parent.describeApproximatePaintClip(child);
    if (clip != null) {
      final toBox = Matrix4.tryInvert(box.getTransformTo(parent));
      if (toBox != null) {
        visible = visible.intersect(MatrixUtils.transformRect(toBox, clip));
      }
    }
    child = parent;
  }
  final cut = visible.left - whole.left > _tolerance ||
      visible.top - whole.top > _tolerance ||
      whole.right - visible.right > _tolerance ||
      whole.bottom - visible.bottom > _tolerance;
  return cut && !visible.isEmpty ? visible : null;
}
