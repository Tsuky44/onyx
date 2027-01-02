import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../providers/auth_provider.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_type.dart';
import '../../settings_sections.dart';
import '../../user_admin_actions.dart';
import '../admin_prompts.dart';
import '../device_revoke.dart';
import '../settings_ui.dart';
import '../tonight_settings.dart';
import '../user_account_tile.dart';
import '../user_rights.dart';
import 'account_rights_pages.dart';
import 'account_rights_support.dart';
import 'admin_account_row.dart';
import 'arrival_rights_editor.dart';
import 'bulk_rights_draft.dart';
import 'bulk_rights_editor.dart';
import 'user_detail_cards.dart';

/// Les comptes sur un écran de bureau : à gauche la liste, et sous elle
/// [belowList] (les demandes d'accès et les invitations) ; à droite la fiche du
/// compte choisi (ses droits, ses actions, ses appareils).
///
/// Une troisième colonne pour les demandes et les invitations restait vide
/// presque toute la hauteur de la page, et serrait la fiche.
///
/// Remplace, sur un écran large, la liste dont chaque ligne cachait ses
/// actions dans un menu et ses droits dans une feuille : on voit ce qu'un
/// compte peut faire avant de le changer.
class UsersMasterDetail extends StatefulWidget {
  const UsersMasterDetail({super.key, required this.belowList});

  final List<Widget> belowList;

  @override
  State<UsersMasterDetail> createState() => _UsersMasterDetailState();
}

class _UsersMasterDetailState extends State<UsersMasterDetail>
    with UserAdminActions<UsersMasterDetail> {
  List<User>? _users;
  List<ConnectedDevice>? _devices;
  String? _error;
  String? _devicesError;
  late int? _selectedId = AdminAccountChoice.read(context);

  /// Le volet de droite montre le profil par défaut, et non un compte.
  bool _onArrivalRights = false;

  /// Les comptes cochés pour changer leurs droits ensemble ; nul quand la liste
  /// sert à ouvrir une fiche.
  Set<int>? _picked;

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
    if (!await confirmRevokeDevice(context, device) || !mounted) return;
    await revokeDevice(context, device);
    if (mounted) _loadDevices();
  }

  /// Les appareils que la fiche montre elle-même : de quoi arriver à peu près
  /// au bas de la liste des comptes. Un compte a parfois cinquante sessions,
  /// qui poussaient le bas de la page très loin ; elles sont toutes dans
  /// l'onglet Appareils. Plus la carte des droits est longue, moins il y en a.
  int _deviceRows(User user, {required bool editable}) {
    if (user.isOwner || user.isChild) return 10;
    return editable && user.permissions.inviteUsers ? 0 : 6;
  }

  /// La fiche du compte choisi, carte par carte.
  List<Widget> _accountCards(User selected, AuthProvider auth) {
    final isMe = selected.id == auth.currentUser?.id;
    final mayTouch = !selected.isOwner || auth.isOwner;
    return [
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
        maxRows: _deviceRows(selected, editable: mayTouch),
        onShowAll: () {
          AdminAccountChoice.write(context, selected.id);
          SettingsLayout.maybeOf(context)
              ?.openSection(SettingsSections.devices);
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) =>
      AccountRightsSupport(builder: _buildColumns);

  /// [changesRights] : le serveur a un profil par défaut et change plusieurs
  /// comptes d'un coup.
  Widget _buildColumns(BuildContext context, bool changesRights) {
    final users = _users;
    final auth = context.watch<AuthProvider>();
    final me = auth.currentUser;
    final meId = me?.id;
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
      final picked = _picked;
      final changeable = <int>{
        if (changesRights && me != null)
          for (final user in users)
            if (mayChangeWithOthers(user, me)) user.id,
      };
      list = _AccountList(
        users: users,
        selectedId: _onArrivalRights ? null : selected.id,
        meId: meId,
        picked: picked,
        changeable: changeable,
        onPick: (picked) => setState(() => _picked = picked),
        onToggle: (user) => setState(
            () => _picked = togglePicked(_picked ?? const {}, user.id)),
        onSelect: (user) {
          AdminAccountChoice.write(context, user.id);
          setState(() {
            _selectedId = user.id;
            _onArrivalRights = false;
          });
        },
        arrivalRightsSelected: _onArrivalRights,
        onArrivalRights: changesRights
            ? () => setState(() => _onArrivalRights = true)
            : null,
      );
      if (picked != null && me != null) {
        detail = [
          BulkRightsEditor(
            users: [
              for (final user in users)
                if (picked.contains(user.id)) user,
            ],
            viewer: me,
            onSaved: () {
              setState(() => _picked = null);
              reloadUsers();
            },
          ),
        ];
      } else if (_onArrivalRights) {
        detail = const [ArrivalRightsEditor()];
      } else {
        detail = _accountCards(selected, auth);
      }
    }
    return SettingsCardColumns(
      flex: const [2, 3],
      alignBottoms: true,
      columns: [
        [list, ...widget.belowList],
        detail,
      ],
    );
  }
}

/// La liste des comptes : une ligne par compte, la choisie éclairée, puis le
/// profil de ceux qui arriveront.
///
/// « Sélectionner » en fait une liste à cocher : les comptes qu'on ne peut pas
/// changer avec d'autres y restent, en retrait.
class _AccountList extends StatelessWidget {
  const _AccountList({
    required this.users,
    required this.selectedId,
    required this.meId,
    required this.onSelect,
    required this.picked,
    required this.changeable,
    required this.onPick,
    required this.onToggle,
    required this.arrivalRightsSelected,
    required this.onArrivalRights,
  });

  final List<User> users;
  final int? selectedId;
  final int? meId;
  final ValueChanged<User> onSelect;

  /// Les comptes cochés ; nul hors de la sélection.
  final Set<int>? picked;

  /// Les comptes qu'on peut cocher.
  final Set<int> changeable;

  /// Change les comptes cochés ; nul pour quitter la sélection.
  final ValueChanged<Set<int>?> onPick;

  /// Coche ou décoche un compte.
  final ValueChanged<User> onToggle;

  final bool arrivalRightsSelected;

  /// Nul sur un serveur sans profil par défaut.
  final VoidCallback? onArrivalRights;

  Widget _header(Set<int>? picked) {
    final all = picked != null && picked.length == changeable.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 2, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr('Comptes · {0}', [users.length]),
              style: const TextStyle(
                fontSize: AppType.callout,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (picked != null) ...[
            TextButton(
              onPressed: () => onPick(all ? const {} : changeable),
              child:
                  Text(all ? tr('Tout désélectionner') : tr('Tout sélectionner')),
            ),
            TextButton(
              onPressed: () => onPick(null),
              child: Text(tr('Annuler')),
            ),
          ] else if (changeable.length > 1)
            TextButton(
              onPressed: () => onPick(const {}),
              child: Text(tr('Sélectionner')),
            ),
        ],
      ),
    );
  }

  Widget _row(User user, Set<int>? picked) {
    final isPicked = picked?.contains(user.id) ?? false;
    return AdminAccountRow(
      leading: UserAvatar(user.username, size: 34, rounded: true),
      title: user.username,
      subtitle: accountSummary(user),
      selected: picked == null ? user.id == selectedId : isPicked,
      onTap: picked == null
          ? () => onSelect(user)
          : changeable.contains(user.id)
              ? () => onToggle(user)
              : null,
      trailing: picked != null && changeable.contains(user.id)
          ? AccountPickMark(picked: isPicked)
          : user.isOwner
              ? SettingsPill(tr('Propriétaire'), color: AppColors.textPrimary)
              : user.id == meId
                  ? SettingsPill(tr('Vous'))
                  : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final picked = this.picked;
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _header(picked),
          for (final user in users) _row(user, picked),
          if (onArrivalRights != null && picked == null) ...[
            Divider(
              height: 17,
              thickness: 1,
              indent: 10,
              endIndent: 10,
              color: Colors.white.withValues(alpha: 0.06),
            ),
            AdminAccountRow(
              leading: const SettingsIcon(AppIcons.shield),
              title: tr('Profil par défaut'),
              subtitle: tr('Les droits d’un nouveau compte'),
              selected: arrivalRightsSelected,
              onTap: onArrivalRights,
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
            child: Text(
              picked != null
                  ? tr('Le propriétaire, les profils enfants, votre compte et '
                      'ceux qui ont plus de droits que vous se règlent à part.')
                  : tr('Le propriétaire ne peut pas être rétrogradé. '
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
