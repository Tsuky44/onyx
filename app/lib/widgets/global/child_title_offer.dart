import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/title_children.dart';
import '../../models/user.dart';
import '../../services/api_client.dart';
import '../../services/notices/notices.dart';
import 'onyx_dialog.dart';

/// Un parent lance sur l'appareil de [child] un titre que l'âge lui cache : on
/// lui propose de l'ajouter d'abord. Vrai s'il l'a été, et l'ordre peut
/// repartir (ADR 2026-12-18-fytroz-un-parent-pilote-les-appareils-de-son-enfant).
///
/// La question se pose plutôt que d'ajouter sans rien dire : le titre reste
/// visible après la lecture, et un épisode ouvre toute sa série.
Future<bool> offerTitleToChild(
  BuildContext context, {
  required ApiClient api,
  required AccountRef child,
  required int mediaId,
}) async {
  final accepted = await showOnyxDialog<bool>(
    context: context,
    builder: (ctx) => OnyxDialog(
      title: tr('Ce titre est caché à {0}', [child.username]),
      message: tr('L’ajouter le rend visible sur son profil, avec toute la '
          'série s’il s’agit d’un épisode. Vous pourrez le retirer depuis '
          '« Plus » sur sa fiche.'),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
        OnyxDialogAction(
          label: tr('Ajouter et lancer'),
          primary: true,
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  if (accepted != true) return false;
  try {
    await api.setTitleForChild(mediaId, child.id, mark: ChildTitleMark.added);
    return true;
  } catch (e) {
    debugPrint('offerTitleToChild: $e');
    Notices.confirm(tr('L’ajout n’a pas abouti. Réessayez.'), error: true);
    return false;
  }
}
