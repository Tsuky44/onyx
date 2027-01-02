import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../providers/auth_provider.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_type.dart';
import '../../user_admin_actions.dart';
import '../admin_prompts.dart';
import '../permissions_sheet.dart';
import '../settings_labeled_group.dart';
import '../settings_switch_theme.dart';
import '../settings_ui.dart';
import '../tonight_settings.dart';
import '../user_account_tile.dart';
import '../user_rights.dart';
import 'rights_draft.dart';
import 'user_devices_page.dart';

/// La fiche d'un compte sur un téléphone : ses droits, puis ce qu'on peut
/// faire de lui, chaque chose sur sa ligne.
///
/// Les droits changés attendent « Enregistrer », dans une barre qui n'apparaît
/// qu'à ce moment-là. Le reste agit tout de suite, avec les confirmations de
/// [UserAdminActions].
class UserAccountPage extends StatefulWidget {
  const UserAccountPage({super.key, required this.user});

  final User user;

  @override
  State<UserAccountPage> createState() => _UserAccountPageState();
}

class _UserAccountPageState extends State<UserAccountPage>
    with UserAdminActions<UserAccountPage> {
  late User _user = widget.user;
  late RightsDraft _draft = RightsDraft.of(widget.user);
  bool _saving = false;

  bool get _dirty => !_draft.matches(_user);

  @override
  Future<void> reloadUsers() => _reload(keepDraft: _dirty);

  /// [keepDraft] : une autre action (les idées du soir, un mot de passe) ne
  /// doit pas effacer des droits qu'on est en train de changer.
  Future<void> _reload({required bool keepDraft}) async {
    try {
      final users = await context.read<ApiClient>().getUsers();
      if (!mounted) return;
      final fresh = users.where((u) => u.id == _user.id).firstOrNull;
      if (fresh == null) {
        // Le compte vient d'être supprimé : sa fiche n'a plus d'objet.
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _user = fresh;
        // Devenu propriétaire ou enfant, il n'a plus de droits à régler : un
        // brouillon resterait à enregistrer sans qu'on voie lequel.
        if (!keepDraft || fresh.isOwner || fresh.isChild) {
          _draft = RightsDraft.of(fresh);
        }
      });
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await context.read<ApiClient>().updateUserPermissions(
            _user.id,
            _draft.permissions,
            inviteGrants: _draft.inviteGrants,
          );
      userAdminToast(tr('Droits de {0} enregistrés.', [_user.username]));
      if (mounted) await _reload(keepDraft: false);
    } catch (e) {
      userAdminToast(adminErrorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  /// Ce que ses invitations accordent : une feuille à part, pour que la fiche
  /// ne montre pas deux fois la même liste d'interrupteurs.
  void _editInviteGrants() {
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      builder: (_) => Theme(
        data: theme.copyWith(switchTheme: SettingsSwitchTheme.standard),
        child: StatefulBuilder(
          builder: (sheet, setSheetState) => SettingsSheetFrame(
            title: tr('Droits accordés par ses invitations'),
            hint: tr('C’est vous qui décidez ce que ses liens accordent : '
                'la personne qui invite ne choisit rien, elle ne peut '
                'donc pas se fabriquer un compte administrateur.'),
            children: [
              PermissionSwitches(
                value: _draft.inviteGrants,
                locked: const {'manage_users'},
                onChanged: (key, granted) {
                  setState(
                      () => _draft = _draft.withInviteGrant(key, granted));
                  setSheetState(() {});
                },
              ),
              FilledButton(
                onPressed: () => Navigator.of(sheet).pop(),
                child: Text(tr('Terminé')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openDevices() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => UserDevicesPage(user: _user),
      ));

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isMe = auth.currentUser?.id == _user.id;
    final mayTouch = !_user.isOwner || auth.isOwner;
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(tr('Utilisateurs'))),
      bottomNavigationBar: _dirty ? _saveBar() : null,
      body: Theme(
        data: theme.copyWith(switchTheme: SettingsSwitchTheme.standard),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
          children: [
            _header(isMe: isMe),
            const SizedBox(height: 24),
            _rights(),
            ..._account(isMe: isMe, mayTouch: mayTouch, auth: auth),
          ],
        ),
      ),
    );
  }

  Widget _header({required bool isMe}) {
    final created = _user.createdAt;
    final lines = [
      accountShortSummary(_user, isMe: isMe),
      if (_user.otpEnabled) tr('Validation en deux étapes'),
      if (created != null)
        tr('Sur le serveur depuis le {0}', [formatDay(created)]),
    ];
    return Row(
      children: [
        UserAvatar(_user.username, size: 64, rounded: true),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _user.username,
                style: const TextStyle(
                  fontSize: AppType.title1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              for (final line in lines)
                Text(
                  line,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                    height: 1.4,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _rights() {
    // Le propriétaire a tout et un enfant n'a rien : une phrase, pas huit
    // interrupteurs figés.
    if (_user.isOwner || _user.isChild) {
      return SettingsLabeledGroup(
        label: tr('Droits'),
        children: [
          SettingsTile(
            icon: AppIcons.shield,
            title: _user.isOwner ? tr('Propriétaire') : tr('Profil enfant'),
            subtitle: _user.isOwner
                ? tr('Le propriétaire a tous les droits.')
                : tr('Un profil enfant n’a aucun droit. Les siens '
                    'reviennent quand le mode enfant est retiré.'),
          ),
        ],
      );
    }
    final rights = _draft.permissions;
    final granted = permissionLabels
        .where((entry) => readPermission(_draft.inviteGrants, entry.$1))
        .length;
    return SettingsLabeledGroup(
      label: tr('Droits'),
      children: [
        SettingsSwitchTile(
          icon: AppIcons.shield,
          title: tr('Administrateur'),
          subtitle: tr('A tous les droits'),
          value: rights.isAdmin,
          onChanged: _saving
              ? null
              : (value) => setState(() => _draft = _draft.withAdmin(value)),
        ),
        // Un administrateur les a tous : le détail n'apparaît que pour les
        // autres.
        if (!rights.isAdmin)
          for (final (key, label) in permissionLabels)
            SettingsSwitchTile(
              title: tr(label),
              value: readPermission(rights, key),
              onChanged: _saving
                  ? null
                  : (value) =>
                      setState(() => _draft = _draft.withRight(key, value)),
            ),
        if (rights.inviteUsers)
          SettingsTile(
            icon: AppIcons.link,
            title: tr('Droits de ses invitations'),
            onTap: _saving ? null : _editInviteGrants,
            showChevron: true,
            compactTrailing: true,
            trailing: Text(
              granted == 0
                  ? tr('Aucun')
                  : trPlural(granted, '{0} droit', '{0} droits'),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.subhead,
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _account({
    required bool isMe,
    required bool mayTouch,
    required AuthProvider auth,
  }) {
    final actions = UserAccountTile.actionsFor(_user,
        isMe: isMe, viewerIsOwner: auth.isOwner);
    Widget tile(UserAction action) => SettingsTile(
          icon: UserAccountTile.iconOf(action),
          title: UserAccountTile.labelOf(action, _user),
          destructive: action == UserAction.delete,
          showChevron: action != UserAction.delete,
          onTap: () => runUserAction(_user, action),
        );
    // Les droits et les idées du soir ont leur interrupteur ; supprimer est à
    // part, loin du pouce qui vise une autre ligne.
    const elsewhere = {
      UserAction.permissions,
      UserAction.tonight,
      UserAction.delete,
    };
    return [
      SettingsLabeledGroup(
        label: tr('Compte'),
        dividerIndent: 64,
        children: [
          if (_user.supportsTonightChoice)
            UserTonightTile(
              user: _user,
              editable: mayTouch,
              onToggle: () => runUserAction(_user, UserAction.tonight),
            ),
          SettingsTile(
            icon: AppIcons.devices,
            title: tr('Appareils connectés'),
            onTap: _openDevices,
          ),
          for (final action in actions)
            if (!elsewhere.contains(action)) tile(action),
        ],
      ),
      if (actions.contains(UserAction.delete))
        SettingsLabeledGroup(children: [tile(UserAction.delete)]),
    ];
  }

  Widget _saveBar() {
    return Material(
      color: AppColors.surfaceElevated,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() => _draft = RightsDraft.of(_user)),
                  child: Text(tr('Annuler')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child:
                      Text(_saving ? tr('Enregistrement…') : tr('Enregistrer')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
