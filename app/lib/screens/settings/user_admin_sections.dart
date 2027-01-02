import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_client.dart';
import '../../theme/app_icons.dart';
import 'widgets/admin/account_rights_pages.dart';
import 'widgets/admin_prompts.dart';
import 'widgets/settings_labeled_group.dart';
import 'widgets/settings_ui.dart';
import 'invitation_link.dart';
import 'user_admin_actions.dart';
import 'widgets/user_account_tile.dart';

export 'widgets/admin_prompts.dart' show promptPassword;
export 'widgets/user_rights.dart';

/// Accounts list with their rights. Only rendered for holders of manage_users.
///
/// Rend son propre groupe : le compte du titre (« Comptes · 4 ») vient de la
/// liste chargée.
class UsersSection extends StatefulWidget {
  const UsersSection({super.key});

  @override
  State<UsersSection> createState() => _UsersSectionState();
}

class _UsersSectionState extends State<UsersSection>
    with UserAdminActions<UsersSection> {
  List<User> _users = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final users = await context.read<ApiClient>().getUsers();
      if (!mounted) return;
      setState(() {
        _users = users;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = adminErrorText(e);
      });
      // Rights may have been taken away while this screen was open.
      context.read<AuthProvider>().refreshProfile();
    }
  }

  @override
  Future<void> reloadUsers() => _load();

  @override
  Widget build(BuildContext context) {
    final footer = tr('Le propriétaire ne peut pas être rétrogradé. '
        'Réinitialiser un mot de passe déconnecte tous les '
        'appareils du compte.');
    if (_loading) {
      return SettingsGroup(
        title: tr('Comptes'),
        footer: footer,
        padded: true,
        children: const [SettingsLoading()],
      );
    }
    if (_error != null) {
      return SettingsGroup(
        title: tr('Comptes'),
        padded: true,
        children: [SettingsBanner(_error!, tone: BannerTone.error)],
      );
    }

    final auth = context.watch<AuthProvider>();
    final meId = auth.currentUser?.id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsGroup(
          title: tr('Comptes · {0}', [_users.length]),
          footer: footer,
          children: [
            for (final user in _users)
              UserAccountTile(
                user: user,
                isMe: user.id == meId,
                viewerIsOwner: auth.isOwner,
                onAction: (action) => runUserAction(user, action),
              ),
          ],
        ),
        AccountRightsLinks(
          users: _users,
          viewer: auth.currentUser,
          onChanged: _load,
        ),
      ],
    );
  }
}

/// Invitation links. Visible to anyone holding invite_users; an administrator
/// sees every link, an inviter sees only their own.
class InvitationsSection extends StatefulWidget {
  const InvitationsSection({super.key});

  @override
  State<InvitationsSection> createState() => _InvitationsSectionState();
}

class _InvitationsSectionState extends State<InvitationsSection> {
  List<Invitation> _invitations = const [];
  bool _loading = true;
  bool _creating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final invitations = await context.read<ApiClient>().getInvitations();
      if (!mounted) return;
      setState(() {
        _invitations = invitations;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = adminErrorText(e);
      });
      context.read<AuthProvider>().refreshProfile();
    }
  }

  Future<void> _create() async {
    setState(() => _creating = true);
    final created = await createInvitationLink(context);
    if (!mounted) return;
    setState(() => _creating = false);
    if (created) _load();
  }

  Future<void> _revoke(Invitation invitation) async {
    try {
      await context.read<ApiClient>().revokeInvitation(invitation.token);
      _load();
    } catch (e) {
      _toast(adminErrorText(e), error: true);
    }
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    showSettingsSnack(context, message, error: error);
  }

  String _statusLabel(Invitation invitation) {
    switch (invitation.status) {
      case 'used':
        return invitation.usedBy.isEmpty
            ? tr('Utilisée')
            : tr('Utilisée par {0}', [invitation.usedBy]);
      case 'revoked':
        return tr('Révoquée');
      case 'expired':
        return tr('Expirée');
      default:
        final expires = invitation.expiresAt;
        if (expires == null) return tr('En attente');
        final days = expires.difference(DateTime.now()).inDays;
        return days <= 0
            ? tr('Expire aujourd’hui')
            : tr('Expire dans {0} j', [days]);
    }
  }

  /// [icon] : la pastille de lien, qu'un téléphone n'a pas la place de montrer
  /// à côté de deux commandes.
  Widget _tile(Invitation invitation,
          {required bool isAdmin, bool icon = true}) =>
      SettingsTile(
        icon: icon ? AppIcons.link : null,
        title: invitation.token.length >= 8
            ? invitation.token.substring(0, 8).toUpperCase()
            : invitation.token.toUpperCase(),
        subtitle: isAdmin
            ? tr('{0} · créée par {1}',
                [_statusLabel(invitation), invitation.inviter])
            : _statusLabel(invitation),
        // Deux icônes : elles restent au bout de la ligne dans la colonne
        // étroite de la liste des comptes.
        compactTrailing: true,
        trailing: invitation.isPending
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr('Revoir le lien'),
                    icon: const Icon(AppIcons.link),
                    onPressed: () => showInvitationLink(context, invitation),
                  ),
                  IconButton(
                    tooltip: tr('Révoquer'),
                    icon: const Icon(AppIcons.blocked),
                    onPressed: () => _revoke(invitation),
                  ),
                ],
              )
            : null,
      );

  @override
  Widget build(BuildContext context) {
    final title = tr('Invitations');
    final footer = tr('Liens à usage unique, valables 7 jours. Les droits '
        'accordés sont fixés par un administrateur.');
    if (_loading) {
      return SettingsGroup(
        title: title,
        footer: footer,
        padded: true,
        children: const [SettingsLoading()],
      );
    }

    final isAdmin = context.watch<AuthProvider>().permissions.manageUsers;

    if (SettingsLayout.isHandheld(context)) {
      return SettingsLabeledGroup(
        label: _invitations.isEmpty
            ? title
            : tr('Invitations · {0}', [_invitations.length]),
        footer: footer,
        children: [
          SettingsTile(
            icon: AppIcons.add,
            title: _creating ? tr('Création…') : tr('Générer une invitation'),
            onTap: _creating ? null : _create,
            showChevron: false,
          ),
          if (_error != null)
            SettingsBanner(_error!, tone: BannerTone.error),
          for (final invitation in _invitations)
            _tile(invitation, isAdmin: isAdmin, icon: false),
        ],
      );
    }

    return SettingsGroup(
      title: title,
      footer: footer,
      trailing: TextButton(
        onPressed: _creating ? null : _create,
        child: Text(_creating ? tr('Création…') : tr('Générer une invitation')),
      ),
      children: [
        if (_error != null)
          SettingsBanner(_error!, tone: BannerTone.error)
        else if (_invitations.isEmpty)
          SettingsEmptyNote(tr('Aucune invitation pour le moment.'),
              icon: AppIcons.link),
        for (final invitation in _invitations)
          _tile(invitation, isAdmin: isAdmin),
      ],
    );
  }
}
