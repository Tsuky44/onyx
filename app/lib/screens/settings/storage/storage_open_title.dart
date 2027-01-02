import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../models/models.dart';
import '../../../models/storage_admin.dart';
import '../../../navigation/detail_flight.dart';

/// Ce qui ouvre un titre, depuis le contexte de celui qui l'a touché.
typedef StorageTitleOpener = void Function(
    BuildContext context, StorageItem item);

/// Ouvre la fiche du catalogue d'un titre, par-dessus le stockage : il reste
/// monté dessous, et le retour le retrouve tel quel (filtres, titres cochés,
/// fiche ouverte, défilement).
void openStorageTitle(BuildContext context, StorageItem item) {
  final poster = item.posterUrl ?? '';
  unawaited(openMediaDetail(
    context,
    Media(
      id: item.id,
      type: item.isShow ? MediaType.show : MediaType.movie,
      title: item.title,
      duration: 0,
      posterUrl: poster.isEmpty ? null : poster,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    ),
    measureCard: false,
  ));
}
