import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../providers/auth_provider.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';
import '../../user_admin_actions.dart';
import '../admin_prompts.dart';
import '../settings_ui.dart';
import '../tonight_settings.dart';
import '../user_account_tile.dart';
import '../user_rights.dart';
import 'user_detail_cards.dart';

/// Les comptes sur un écran de bureau : la liste à gauche, la fiche du compte
/// choisi au milieu (ses droits, ses actions, ses appareils), et à droite
/// [side] — les demandes d'accès et les invitations.
///
/// Remplace, sur un écran large, la liste dont chaque ligne cachait ses
/// actions dans un menu et ses droits dans une feuille : on voit ce qu'un
/// compte peut faire avant de le changer.
class UsersMasterDetail extends StatefulWidget {
  const UsersMasterDetail({super.key, required this.side});

  final List<Widget> side;

  @override
  State<UsersMasterDetail> createState() => _UsersMasterDetailState();
}

class _UsersMasterDetailState extends State<UsersMasterDetail>
    with UserAdminActions<UsersMasterDetail> {
  List<User>? _users;
  List<ConnectedDevice>? _devices;
  String? _error;
  String? _devicesError;
  int? _selectedId;

  @override
  void initState() {
    super.initState();
    reloadUsers();
    _loadDevices();
  }

  @override
  Future<void> reloadUsers() async {
    try {
      final users = await context.read<ApiClient>().getUsers();
      if (!mounted) return;
      setState(() {
        _users = users;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = adminErrorText(e));
      // Les droits ont pu être retirés pendant que l'écran était ouvert.
      context.read<AuthProvider>().refreshProfile();
    }
  }

  Future<void> _loadDevices() async {
    try {
      final devices = await context.read<ApiClient>().getAllDevices();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _devicesError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _devicesError =
          settingsErrorText(e, tr('Impossible de charger les appareils.')));
    }
  }

  Future<void> _revoke(ConnectedDevice device) async {
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Déconnecter {0} ?', [device.displayName]),
      message: tr(
          '{0} devra se reconnecter sur cet appareil. Une lecture en '
          'cours s’arrêtera.',
          [device.username]),
      confirmLabel: tr('Déconnecter'),
    );
    if (!confirmed || !mounted) return;
    try {
      await context.read<ApiClient>().revokeAnyDevice(device.id);
      if (mounted) {
        showSettingsSnack(context, tr('{0} déconnecté.', [device.displayName]));
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Échec de la déconnexion.')),
            error: true);
      }
    }
    if (mounted) _loadDevices();
  }

  @override
  Widget build(BuildContext context) {
    final users = _users;
    final auth = context.watch<AuthProvider>();
    final meId = auth.currentUser?.id;
    final Widget list;
    final List<Widget> detail;
    if (_error != null) {
      list = SettingsBanner(_error!, tone: BannerTone.error);
      detail = const [];
    } else if (users == null) {
      list = SettingsGroup(
        icon: Icons.group_rounded,
        title: tr('Comptes'),
        children: const [SettingsLoading()],
      );
      detail = const [];
    } else {
      final selected =
          users.where((u) => u.id == _selectedId).firstOrNull ?? users.first;
      list = _AccountList(
        users: users,
        selectedId: selected.id,
        meId: meId,
        onSelect: (user) => setState(() => _selectedId = user.id),
      );
      final isMe = selected.id == meId;
      final mayTouch = !selected.isOwner || auth.isOwner;
      detail = [
        UserProfileCard(
          user: selected,
          isMe: isMe,
          viewerIsOwner: auth.isOwner,
          onAction: (action) => runUserAction(selected, action),
        ),
        UserRightsCard(
          // Une autre fiche, ou les mêmes droits relus après un
          // enregistrement : le brouillon repart de ce que dit le serveur.
          key: ValueKey('${selected.id}:${selected.permissions.toJson()}:'
              '${selected.inviteGrants.toJson()}:${selected.childMaxAge}'),
          user: selected,
          editable: mayTouch,
          onSaved: reloadUsers,
        ),
        UserTonightCard(
          user: selected,
          editable: mayTouch,
          onToggle: () => runUserAction(selected, UserAction.tonight),
        ),
        UserDevicesCard(
          username: selected.username,
          devices: _devices?.where((d) => d.userId == selected.id).toList(),
          error: _devicesError,
          onRevoke: _revoke,
        ),
      ];
    }
    return SettingsCardColumns(
      flex: const [3, 5, 4],
      columns: [
        [list],
        detail,
        widget.side,
      ],
    );
  }
}

/// La liste des comptes : une ligne par compte, la choisie éclairée.
class _AccountList extends StatelessWidget {
  const _AccountList({
    required this.users,
    required this.selectedId,
    required this.meId,
    required this.onSelect,
  });

  final List<User> users;
  final int selectedId;
  final int? meId;
  final ValueChanged<User> onSelect;

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Text(
              tr('Comptes · {0}', [users.length]),
              style: const TextStyle(
                fontSize: AppType.callout,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final user in users)
            _AccountRow(
              user: user,
              isMe: user.id == meId,
              selected: user.id == selectedId,
              onTap: () => onSelect(user),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
            child: Text(
              tr('Le propriétaire ne peut pas être rétrogradé. '
                  'Réinitialiser un mot de passe déconnecte tous les '
                  'appareils du compte.'),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.footnote,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.user,
    required this.isMe,
    required this.selected,
    required this.onTap,
  });

  final User user;
  final bool isMe;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                UserAvatar(user.username, size: 34, rounded: true),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppType.body,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        accountSummary(user),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.footnote,
                        ),
                      ),
                    ],
                  ),
                ),
                if (user.isOwner)
                  SettingsPill(tr('Propriétaire'), color: AppColors.textPrimary)
                else if (isMe)
                  SettingsPill(tr('Vous')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
