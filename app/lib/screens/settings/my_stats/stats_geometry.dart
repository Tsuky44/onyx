import 'dart:math' as math;
import 'dart:ui';

/// Range des valeurs en mosaïque (« squarified treemap ») : chaque case a une
/// surface proportionnelle, et la forme la moins allongée possible. Rend un
/// rectangle par valeur, vide pour une valeur nulle.
List<Rect> mosaic(List<double> values, Rect bounds) {
  final out = List.filled(values.length, Rect.zero);
  final total = values.fold<double>(0, (s, v) => s + v);
  if (total <= 0 || bounds.isEmpty) return out;
  final scale = bounds.width * bounds.height / total;
  final queue = [
    for (var i = 0; i < values.length; i++)
      if (values[i] > 0) (index: i, area: values[i] * scale),
  ]..sort((a, b) => b.area.compareTo(a.area));

  var free = bounds;
  var next = 0;
  while (next < queue.length && !free.isEmpty) {
    final side = math.min(free.width, free.height);
    final row = <({int index, double area})>[];
    var rowArea = 0.0;
    var worst = double.infinity;
    while (next < queue.length) {
      final item = queue[next];
      final area = rowArea + item.area;
      final largest = row.isEmpty ? item.area : row.first.area;
      // Le pire rapport largeur/hauteur de la rangée si on y ajoutait ce titre.
      final ratio = math.max(
        side * side * largest / (area * area),
        area * area / (side * side * item.area),
      );
      if (row.isNotEmpty && ratio > worst) break;
      worst = ratio;
      rowArea = area;
      row.add(item);
      next++;
    }
    final depth = rowArea / side;
    final wide = free.width >= free.height;
    var along = 0.0;
    for (final item in row) {
      final length = item.area / depth;
      out[item.index] = wide
          ? Rect.fromLTWH(free.left, free.top + along, depth, length)
          : Rect.fromLTWH(free.left + along, free.top, length, depth);
      along += length;
    }
    free = wide
        ? Rect.fromLTRB(math.min(free.left + depth, free.right), free.top,
            free.right, free.bottom)
        : Rect.fromLTRB(free.left, math.min(free.top + depth, free.bottom),
            free.right, free.bottom);
  }
  return out;
}

/// La hauteur de chaque rangée d'une grille qui remplit la page : sa part de la
/// place, jamais moins que son minimum. Quand les minimums ne tiennent pas, la
/// somme dépasse [available] et la page défile.
List<double> fitRows(double available, List<({double min, double flex})> rows) {
  final heights = [for (final row in rows) row.min];
  final open = {for (var i = 0; i < rows.length; i++) i};
  var room = available;
  while (open.isNotEmpty) {
    final flex = open.fold<double>(0, (s, i) => s + rows[i].flex);
    final tooSmall = [
      for (final i in open)
        if (room * rows[i].flex / flex < rows[i].min) i,
    ];
    if (tooSmall.isEmpty) {
      for (final i in open) {
        heights[i] = room * rows[i].flex / flex;
      }
      break;
    }
    for (final i in tooSmall) {
      room -= rows[i].min;
      open.remove(i);
    }
  }
  return heights;
}

/// Le pas d'une échelle : le plus petit de [steps] qui ne trace pas plus de
/// [lines] traits sous [top].
int axisStep(num top, List<int> steps, {double lines = 4.6}) =>
    steps.firstWhere((step) => top / step <= lines, orElse: () {
      // Au-delà du dernier pas prévu, ses multiples.
      return steps.last * (top / steps.last / lines).ceil();
    });
