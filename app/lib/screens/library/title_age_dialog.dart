import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/notices/notices.dart';
import '../../theme/app_icons.dart';
import '../../widgets/global/onyx_menu.dart';
import '../settings/widgets/admin_prompts.dart';
import '../settings/widgets/settings_pick_dialog.dart';

/// Les âges qu'on peut donner à un titre. 18 le cache à tout profil enfant, sauf
/// à celui à qui un parent l'a ajouté (child_title_items.dart).
const List<int> titleAges = [0, 6, 10, 12, 16, 18];

/// « Âge conseillé… », dans la section Administration du menu « Plus » d'une
/// fiche. L'appelant vérifie `manageLibrary` et que le serveur connaît les
/// profils enfants.
OnyxMenuItem<VoidCallback> titleAgeMenuItem(
  BuildContext context,
  ApiClient api,
  Media media,
) =>
    OnyxMenuItem(
      value: () => editTitleAge(context, api: api, media: media),
      icon: AppIcons.person,
      label: tr('Âge conseillé…'),
      subtitle: tr('Pour les profils enfants'),
    );

/// Montre l'âge conseillé d'un film ou d'une série et le remplace au choix :
/// TMDB se trompe parfois, et ne connaît pas une vidéo de famille.
Future<void> editTitleAge(
  BuildContext context, {
  required ApiClient api,
  required Media media,
}) async {
  try {
    final age = await api.getTitleAge(media.id);
    if (!context.mounted) return;
    final tmdbAge = age.tmdbAge;
    // Un record, parce que « Automatique » vaut null et qu'un dialogue annulé
    // rend null aussi.
    final choice = await pickSettingsOption<({int? age})>(
      context,
      title: tr('Âge conseillé'),
      message: tr('Un profil enfant ne voit {0} que s’il a cet âge.',
          [media.title]),
      current: (age: age.manualAge),
      options: [
        (
          (age: null),
          tmdbAge == null
              ? tr('Automatique · âge inconnu, caché')
              : tr('Automatique · {0}', [titleAgeLabel(tmdbAge)]),
        ),
        for (final value in titleAges) ((age: value), titleAgeLabel(value)),
      ],
    );
    if (choice == null || choice.age == age.manualAge) return;
    await api.setTitleAge(media.id, choice.age);
    Notices.confirm(tr('Âge conseillé enregistré'));
  } catch (e) {
    Notices.confirm(adminErrorText(e), error: true);
  }
}

String titleAgeLabel(int age) =>
    age <= 0 ? tr('Tous publics') : tr('Dès {0} ans', [age]);
