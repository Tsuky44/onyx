import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';

/// « Annuler » et le bouton qui enregistre, au bas d'une liste de droits qu'on
/// vient de changer.
class RightsSaveRow extends StatelessWidget {
  const RightsSaveRow({
    super.key,
    required this.label,
    required this.saving,
    required this.onCancel,
    required this.onSave,
  });

  final String label;
  final bool saving;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton(
              onPressed: saving ? null : onCancel,
              child: Text(tr('Annuler')),
            ),
            FilledButton(
              onPressed: saving ? null : onSave,
              child: Text(saving ? tr('Enregistrement…') : label),
            ),
          ],
        ),
      );
}
