import 'package:flutter/widgets.dart';

import '../list_detail_view.dart';
import '../list_drop_target.dart';

/// Le plateau où une liste se range : il sait où sont, à l'écran, les
/// catégories et les affiches, suit le titre qu'on glisse et dit où il se
/// poserait ([target]).
///
/// La cible se calcule à partir de la position du pointeur ([resolveDrop]),
/// pas avec une zone de dépôt par affiche : entre deux affiches, à côté de la
/// dernière ou sous la grille, on est encore dans la catégorie, et un titre
/// lâché là doit y tomber.
class ListDragBoard {
  /// Le titre qu'on tient, ou null.
  final ValueNotifier<int?> dragging = ValueNotifier(null);

  /// Où il se poserait ; null hors d'un glissé.
  final ValueNotifier<ListDropTarget?> target = ValueNotifier(null);

  List<WatchListGroup> _groups = const [];
  bool _headers = false;
  final Map<int, BuildContext> _tiles = {};
  final Map<int, BuildContext> _zones = {};
  BuildContext? _newSection;
  Offset? _pointer;

  /// Ce que la grille montre : ses groupes dans l'ordre, et si chacun a son
  /// en-tête. Sans en-tête, la liste n'a qu'un groupe, qui prend tout.
  void layout(List<WatchListGroup> groups, {required bool headers}) {
    _groups = groups;
    _headers = headers;
  }

  void addTile(int itemId, BuildContext context) => _tiles[itemId] = context;

  void removeTile(int itemId, BuildContext context) {
    if (identical(_tiles[itemId], context)) _tiles.remove(itemId);
  }

  void addZone(int sectionId, BuildContext context) =>
      _zones[sectionId] = context;

  void removeZone(int sectionId, BuildContext context) {
    if (identical(_zones[sectionId], context)) _zones.remove(sectionId);
  }

  /// La bande « Nouvelle catégorie », où un titre lâché en ouvre une.
  void addNewSection(BuildContext context) => _newSection = context;

  void removeNewSection(BuildContext context) {
    if (identical(_newSection, context)) _newSection = null;
  }

  /// Le contexte de l'en-tête d'une catégorie, pour la faire venir à l'écran.
  BuildContext? zoneContext(int sectionId) => _zones[sectionId];

  void start(int itemId) => dragging.value = itemId;

  /// Le pointeur qui tient le titre est à [at], en coordonnées de l'écran.
  void move(Offset at) {
    _pointer = at;
    final moved = dragging.value;
    target.value = moved == null ? null : _resolve(at, moved);
  }

  /// La page a défilé sous un pointeur immobile : la cible n'est plus la même.
  void refresh() {
    final at = _pointer;
    if (at != null && dragging.value != null) move(at);
  }

  /// Le titre est lâché : rend où, et oublie le glissé.
  ListDropTarget? finish() {
    final landed = target.value;
    dragging.value = null;
    target.value = null;
    _pointer = null;
    return landed;
  }

  void dispose() {
    dragging.dispose();
    target.dispose();
  }

  static Rect? _rectOf(BuildContext? context) {
    if (context == null || !context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final origin = box.localToGlobal(Offset.zero);
    // Une affiche gardée en vie hors de l'écran n'a plus de place : sa
    // transformation est nulle, et sa position n'est pas un nombre.
    if (!origin.isFinite) return null;
    return origin & box.size;
  }

  ListDropTarget? _resolve(Offset at, int movedId) {
    final zones = <DropZone>[];
    for (final group in _groups) {
      final header = _headers ? _rectOf(_zones[group.sectionId]) : null;
      if (_headers && header == null) continue;
      final tiles = <int, Rect>{};
      for (final item in group.items) {
        final rect = _rectOf(_tiles[item.id]);
        if (rect != null) tiles[item.id] = rect;
      }
      zones.add(DropZone(
        sectionId: group.sectionId,
        top: header?.top ?? double.negativeInfinity,
        itemIds: [for (final item in group.items) item.id],
        tiles: tiles,
      ));
    }
    return resolveDrop(
      at: at,
      movedId: movedId,
      zones: zones,
      newSection: _rectOf(_newSection),
    );
  }
}
