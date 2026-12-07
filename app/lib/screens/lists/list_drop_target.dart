import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Où un titre glissé se poserait si on le lâchait maintenant.
@immutable
class ListDropTarget {
  /// Dans la catégorie [sectionId] (0 : hors catégorie), devant [beforeId], ou
  /// à la fin sans lui.
  const ListDropTarget({
    required this.sectionId,
    this.beforeId,
    this.afterId,
    this.moves = true,
  }) : newSection = false;

  /// Sur « Nouvelle catégorie » : le titre en ouvre une et s'y range.
  const ListDropTarget.newSection()
      : sectionId = 0,
        beforeId = null,
        afterId = null,
        moves = true,
        newSection = true;

  final int sectionId;
  final int? beforeId;

  /// Le titre derrière lequel il se pose, quand c'est lui qui le montre le
  /// mieux : au bout d'une rangée, ou à la fin de la catégorie. Ne sert qu'à
  /// dessiner le filet d'insertion.
  final int? afterId;

  /// Faux quand le titre est déjà à cette place : le lâcher ne change rien.
  final bool moves;
  final bool newSection;

  @override
  bool operator ==(Object other) =>
      other is ListDropTarget &&
      other.sectionId == sectionId &&
      other.beforeId == beforeId &&
      other.afterId == afterId &&
      other.moves == moves &&
      other.newSection == newSection;

  @override
  int get hashCode =>
      Object.hash(sectionId, beforeId, afterId, moves, newSection);

  @override
  String toString() => newSection
      ? 'ListDropTarget.newSection'
      : 'ListDropTarget(section $sectionId, before $beforeId, after $afterId'
          '${moves ? '' : ', stays'})';
}

/// Une catégorie telle qu'elle est à l'écran pendant qu'on glisse un titre.
@immutable
class DropZone {
  const DropZone({
    required this.sectionId,
    required this.top,
    required this.itemIds,
    this.tiles = const {},
  });

  final int sectionId;

  /// Le haut de la catégorie à l'écran. Elle descend jusqu'au haut de la
  /// suivante : l'en-tête, la grille et le vide autour en font partie.
  final double top;

  /// Tous ses titres, dans l'ordre de la liste.
  final List<int> itemIds;

  /// Les affiches que l'écran montre, par titre. Une catégorie repliée n'en
  /// a aucune.
  final Map<int, Rect> tiles;
}

/// Où se pose le titre [movedId] tenu à [at], devant [zones] données de haut
/// en bas.
///
/// La catégorie est celle dont la bande contient le pointeur, et la dernière
/// descend jusqu'au bas de l'écran : lâcher sous les catégories, c'est lâcher
/// dans la dernière, « Sans catégorie » quand on range. Dans la catégorie, le
/// titre va à la fin, sauf si le pointeur est à la hauteur d'une rangée
/// d'affiches : il se glisse alors devant la première dont il n'a pas passé
/// le milieu. [newSection] est la bande « Nouvelle catégorie », qui passe
/// avant tout. [rowSlack] élargit chaque rangée de moins que la moitié de
/// l'écart entre deux : entre elles, le pointeur reste à une seule.
ListDropTarget? resolveDrop({
  required Offset at,
  required int movedId,
  required List<DropZone> zones,
  Rect? newSection,
  double rowSlack = 5,
}) {
  if (newSection != null && newSection.inflate(rowSlack).contains(at)) {
    return const ListDropTarget.newSection();
  }
  if (zones.isEmpty) return null;
  // La dernière catégorie qui commence au-dessus du pointeur. Celles que la
  // page n'a pas encore fait monter s'empilent au bas de l'écran, au même
  // endroit : à hauteur égale, c'est la première qui compte.
  var zone = zones.first;
  for (final z in zones) {
    if (z.top <= at.dy && z.top > zone.top) zone = z;
  }
  // Sous la bande « Nouvelle catégorie », c'est la dernière catégorie, même
  // dans l'écart qui les sépare.
  if (newSection != null && at.dy > newSection.bottom) zone = zones.last;

  final order = zone.itemIds;
  ListDropTarget stays() =>
      ListDropTarget(sectionId: zone.sectionId, moves: false);

  ListDropTarget before(int id) {
    final index = order.indexOf(id);
    if (id == movedId || (index > 0 && order[index - 1] == movedId)) {
      return stays();
    }
    return ListDropTarget(sectionId: zone.sectionId, beforeId: id);
  }

  ListDropTarget after(int id) {
    if (id == movedId) return stays();
    final rest = order.sublist(order.indexOf(id) + 1);
    if (rest.isNotEmpty && rest.first == movedId) return stays();
    return ListDropTarget(
      sectionId: zone.sectionId,
      beforeId: rest.firstOrNull,
      afterId: id,
    );
  }

  final row = [
    for (final id in order)
      if (zone.tiles[id] case final rect?
          when at.dy >= rect.top - rowSlack && at.dy <= rect.bottom + rowSlack)
        id,
  ];
  if (row.isEmpty) {
    if (order.isEmpty) return ListDropTarget(sectionId: zone.sectionId);
    return after(order.last);
  }
  for (final id in row) {
    if (at.dx < zone.tiles[id]!.center.dx) return before(id);
  }
  return after(row.last);
}
