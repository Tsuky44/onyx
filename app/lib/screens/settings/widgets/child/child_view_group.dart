import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/child_page.dart';
import '../../../../theme/app_icons.dart';
import '../child_mode_dialog.dart' show childAges;
import '../settings_ui.dart';

/// Ce que l'enfant voit du catalogue : jusqu'à un âge, ou seulement ce que ses
/// parents lui ont choisi.
class ChildViewGroup extends StatelessWidget {
  const ChildViewGroup(
      {super.key, required this.page, required this.onChanged});

  final ChildPage page;

  /// Null pendant un envoi.
  final void Function(int maxAge, bool selectionOnly)? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    final ages = {...childAges, page.maxAge}.toList()..sort();
    return SettingsGroup(
      icon: AppIcons.person,
      title: tr('Ce que {0} voit', [page.username]),
      children: [
        SettingsSwitchTile(
          title: tr('Sélection seulement'),
          subtitle: tr('Uniquement les titres que ses parents lui ajoutent, '
              'quel que soit leur âge.'),
          value: page.selectionOnly,
          onChanged:
              change == null ? null : (value) => change(page.maxAge, value),
        ),
        if (!page.selectionOnly)
          SettingsChoiceTile<int>(
            title: tr('Titres conseillés jusqu’à'),
            value: page.maxAge,
            options: [
              for (final age in ages) (age, tr('{0} ans', [age])),
            ],
            onChanged: (age) {
              if (age != page.maxAge) change?.call(age, false);
            },
          ),
      ],
    );
  }
}
