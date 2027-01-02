import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_icons.dart';
import '../admin_prompts.dart';
import '../settings_ui.dart';
import '../user_rights.dart';
import 'bulk_rights_draft.dart';
import 'rights_save_row.dart';

/// Les droits de plusieurs comptes choisis, en interrupteurs. Chaque ligne dit
/// ce qui va changer, et pour combien d'entre eux, avant qu'on l'applique.
class BulkRightsEditor extends StatefulWidget {
  const BulkRightsEditor({
    super.key,
    required this.users,
    required this.viewer,
    required this.onSaved,
  });

  final List<User> users;
  final User viewer;
  final VoidCallback onSaved;

  @override
  State<BulkRightsEditor> createState() => _BulkRightsEditorState();
}

class _BulkRightsEditorState extends State<BulkRightsEditor> {
  late BulkRightsDraft _draft = BulkRightsDraft(widget.users);
  bool _saving = false;
  String? _error;

  @override
  void didUpdateWidget(BulkRightsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _draft = _draft.forUsers(widget.users);
  }

  Future<void> _applyArrivalRights(Set<String> beyond) async {
    setState(() => _error = null);
    try {
      final rights = await context.read<ApiClient>().getArrivalRights();
      if (!mounted) return;
      setState(() => _draft = _draft.matching(rights, except: beyond));
    } catch (e) {
      if (mounted) setState(() => _error = adminErrorText(e));
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final users = await context.read<ApiClient>().updateAccountRights(
        [for (final user in _draft.users) user.id],
        grant: _draft.granted,
        revoke: _draft.revoked,
      );
      if (!mounted) return;
      showSettingsSnack(
          context,
          trPlural(users.length, 'Droits de {0} compte enregistrés.',
              'Droits de {0} comptes enregistrés.'));
      widget.onSaved();
    } catch (e) {
      if (mounted) setState(() => _error = adminErrorText(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  String? _note(String key, {required bool locked}) {
    final changed = _draft.changed(key);
    if (changed > 0) {
      return _draft.isOn(key)
          ? trPlural(
              changed, 'Sera donné à {0} compte', 'Sera donné à {0} comptes')
          : trPlural(
              changed, 'Sera retiré à {0} compte', 'Sera retiré à {0} comptes');
    }
    if (locked) return tr('Vous n’avez pas ce droit');
    if (!_draft.isMixed(key)) return null;
    return trPlural(_draft.holders(key), '{0} compte sur {1}',
        '{0} comptes sur {1}', [_draft.users.length]);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.users.length;
    final error = _error;
    final beyond = rightsBeyond(widget.viewer);
    return SettingsGroup(
      icon: AppIcons.shield,
      title: count == 0
          ? tr('Droits')
          : trPlural(
              count, '{0} compte sélectionné', '{0} comptes sélectionnés'),
      footer: count == 0
          ? null
          : tr('Un droit que vous ne touchez pas reste ce qu’il est pour '
              'chaque compte.'),
      children: [
        if (error != null) SettingsBanner(error, tone: BannerTone.error),
        if (count == 0)
          SettingsEmptyNote(tr('Choisissez les comptes à modifier.'),
              icon: AppIcons.person)
        else ...[
          SettingsTile(
            icon: AppIcons.reset,
            title: tr('Reprendre le profil par défaut'),
            subtitle: tr('Règle les droits comme ceux d’un nouveau compte'),
            showChevron: false,
            onTap: _saving ? null : () => _applyArrivalRights(beyond),
          ),
          for (final (key, label) in permissionLabels)
            SettingsSwitchTile(
              title: tr(label),
              subtitle: _note(key, locked: beyond.contains(key)),
              value: _draft.isOn(key),
              onChanged: _saving || beyond.contains(key)
                  ? null
                  : (_) => setState(() => _draft = _draft.toggle(key)),
            ),
          if (!_draft.isEmpty)
            RightsSaveRow(
              label: trPlural(
                  count, 'Appliquer à {0} compte', 'Appliquer à {0} comptes'),
              saving: _saving,
              onCancel: () =>
                  setState(() => _draft = BulkRightsDraft(widget.users)),
              onSave: _save,
            ),
        ],
      ],
    );
  }
}
