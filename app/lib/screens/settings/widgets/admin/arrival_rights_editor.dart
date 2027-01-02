import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../providers/auth_provider.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_icons.dart';
import '../admin_prompts.dart';
import '../settings_ui.dart';
import '../user_rights.dart';
import 'bulk_rights_draft.dart';
import 'rights_save_row.dart';

/// Le profil par défaut : les droits d'un compte qui arrive, par une invitation
/// ou une demande acceptée. Rien n'est envoyé avant « Enregistrer ».
class ArrivalRightsEditor extends StatefulWidget {
  const ArrivalRightsEditor({super.key});

  @override
  State<ArrivalRightsEditor> createState() => _ArrivalRightsEditorState();
}

class _ArrivalRightsEditorState extends State<ArrivalRightsEditor> {
  /// Ce que le serveur connaît ; nul pendant le chargement.
  Permissions? _saved;
  Permissions _draft = const Permissions();
  bool _saving = false;
  String? _error;

  bool get _dirty => !mapEquals(_draft.toJson(), _saved?.toJson());

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _accept(Permissions rights) => setState(() {
        _saved = rights;
        _draft = rights;
        _error = null;
      });

  Future<void> _load() async {
    try {
      final rights = await context.read<ApiClient>().getArrivalRights();
      if (mounted) _accept(rights);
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
      final rights = await context.read<ApiClient>().saveArrivalRights(_draft);
      if (!mounted) return;
      _accept(rights);
      showSettingsSnack(context, tr('Profil par défaut enregistré.'));
    } catch (e) {
      if (mounted) setState(() => _error = adminErrorText(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    final error = _error;
    final viewer = context.watch<AuthProvider>().currentUser;
    final beyond = viewer == null ? const <String>{} : rightsBeyond(viewer);
    return SettingsGroup(
      icon: AppIcons.shield,
      title: tr('Profil par défaut'),
      subtitle: saved == null ? null : permissionsSummary(_draft),
      footer: tr('Ce que reçoit un compte créé par une invitation ou une '
          'demande d’accès. Les comptes et les liens déjà créés ne changent '
          'pas.'),
      children: [
        if (error != null) SettingsBanner(error, tone: BannerTone.error),
        if (saved == null && error == null) const SettingsLoading(),
        if (saved == null && error != null)
          SettingsTile(
            icon: AppIcons.refresh,
            title: tr('Réessayer'),
            showChevron: false,
            onTap: () {
              setState(() => _error = null);
              _load();
            },
          ),
        if (saved != null) ...[
          for (final (key, label) in permissionLabels)
            SettingsSwitchTile(
              title: tr(label),
              // Un lien qui circule ferait un administrateur de qui le trouve.
              subtitle: key == 'manage_users'
                  ? tr('Se donne compte par compte')
                  : beyond.contains(key)
                      ? tr('Vous n’avez pas ce droit')
                      : null,
              value: readPermission(_draft, key),
              onChanged: _saving ||
                      key == 'manage_users' ||
                      beyond.contains(key)
                  ? null
                  : (on) =>
                      setState(() => _draft = writePermission(_draft, key, on)),
            ),
          if (_dirty)
            RightsSaveRow(
              label: tr('Enregistrer'),
              saving: _saving,
              onCancel: () => _accept(saved),
              onSave: _save,
            ),
        ],
      ],
    );
  }
}
