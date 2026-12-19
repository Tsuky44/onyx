import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_icons.dart';
import '../../../widgets/global/onyx_dialog.dart';
import 'settings_ui.dart';

/// Un dialogue qui propose quelques lignes et rend celle qu'on touche : le
/// compte à lier, celui à dissocier. [message] se lit sous le titre ; « Annuler »
/// ferme sans rien rendre. [current] est coché : le réglage en place.
Future<T?> pickSettingsOption<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<(T, String)> options,
  T? current,
}) {
  return showOnyxDialog<T>(
    context: context,
    builder: (ctx) => OnyxDialog(
      title: title,
      message: message,
      content: SettingsGroup(
        dividerIndent: 16,
        children: [
          for (final (value, label) in options)
            SettingsTile(
              title: label,
              onTap: () => Navigator.of(ctx).pop(value),
              showChevron: false,
              trailing: value == current ? const Icon(AppIcons.check) : null,
              compactTrailing: true,
            ),
        ],
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(ctx).pop(),
        ),
      ],
    ),
  );
}
