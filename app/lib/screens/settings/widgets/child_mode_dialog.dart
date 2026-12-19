import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import 'settings_pick_dialog.dart';

/// Les âges proposés pour un profil enfant : ceux des classifications
/// françaises, plus 6 ans, que TMDB tient de l'Allemagne.
const List<int> childAges = [6, 10, 12, 16];

/// Demande jusqu'à quel âge le profil de [user] voit les titres. Rend 0 pour
/// retirer le mode enfant, null pour ne rien changer.
Future<int?> pickChildAge(BuildContext context, User user) =>
    pickSettingsOption<int>(
      context,
      title: tr('Mode enfant de {0}', [user.username]),
      // Le code se dit ici : sans lui, la limite se contourne en deux gestes.
      message: tr('Ce profil ne verra que les titres conseillés jusqu’à l’âge '
          'choisi, sans demandes ni administration. Un titre dont l’âge est '
          'inconnu reste caché.\n\n'
          'Protégez les profils adultes par un code : sans lui, un enfant les '
          'ouvre depuis « Qui regarde ? ».'),
      current: user.childMaxAge,
      options: [
        for (final age in childAges) (age, tr('Jusqu’à {0} ans', [age])),
        if (user.isChild) (0, tr('Retirer le mode enfant')),
      ],
    );
