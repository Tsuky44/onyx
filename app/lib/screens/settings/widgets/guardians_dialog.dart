import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../widgets/global/onyx_dialog.dart';
import 'settings_ui.dart';

/// Demande quels comptes sont les parents de [child], parmi [accounts]. Rend
/// leurs identifiants, ou null pour ne rien changer.
///
/// Un profil enfant n'est jamais proposé : le serveur le refuserait.
Future<Set<int>?> pickGuardians(
  BuildContext context, {
  required User child,
  required List<User> accounts,
}) =>
    showOnyxDialog<Set<int>>(
      context: context,
      builder: (_) => _GuardiansDialog(
        child: child,
        adults: [
          for (final account in accounts)
            if (!account.isChild) account,
        ],
      ),
    );

class _GuardiansDialog extends StatefulWidget {
  const _GuardiansDialog({required this.child, required this.adults});

  final User child;
  final List<User> adults;

  @override
  State<_GuardiansDialog> createState() => _GuardiansDialogState();
}

class _GuardiansDialogState extends State<_GuardiansDialog> {
  late final Set<int> _picked = {
    for (final guardian in widget.child.guardians) guardian.id,
  };

  @override
  Widget build(BuildContext context) {
    return OnyxDialog(
      title: tr('Parents de {0}', [widget.child.username]),
      message: tr('Un parent ajoute des films et des séries à ce profil, même '
          'au-dessus de son âge, depuis le menu « Plus » d’une fiche. Il n’a '
          'besoin d’aucun autre droit.'),
      content: SettingsGroup(
        dividerIndent: 16,
        children: [
          for (final adult in widget.adults)
            SettingsSwitchTile(
              title: adult.username,
              value: _picked.contains(adult.id),
              onChanged: (on) => setState(() =>
                  on ? _picked.add(adult.id) : _picked.remove(adult.id)),
            ),
        ],
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        OnyxDialogAction(
          label: tr('Enregistrer'),
          primary: true,
          onPressed: () => Navigator.of(context).pop(_picked),
        ),
      ],
    );
  }
}
