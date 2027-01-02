import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';
import '../admin_prompts.dart';
import '../permissions_sheet.dart';
import '../settings_ui.dart';
import '../user_account_tile.dart';
import '../user_rights.dart';

/// La fiche d'un compte sur un écran de bureau : qui il est et ce qu'on peut
/// en faire ([UserProfileCard]), ses droits qu'on change sur place
/// ([UserRightsCard]), les appareils où il est connecté ([UserDevicesCard]).

/// L'en-tête de la fiche : l'avatar, le nom, le rôle, et les actions qui ne
/// sont pas des droits.
class UserProfileCard extends StatelessWidget {
  const UserProfileCard({
    super.key,
    required this.user,
    required this.isMe,
    required this.viewerIsOwner,
    required this.onAction,
  });

  final User user;
  final bool isMe;
  final bool viewerIsOwner;
  final ValueChanged<UserAction> onAction;

  @override
  Widget build(BuildContext context) {
    final actions = UserAccountTile.actionsFor(user,
            isMe: isMe, viewerIsOwner: viewerIsOwner)
        // Les droits et les idées du soir ont leur carte en dessous.
        .where((a) => a != UserAction.permissions && a != UserAction.tonight)
        .toList();
    final created = user.createdAt;
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              UserAvatar(user.username, size: 56, rounded: true),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          user.username,
                          style: const TextStyle(
                            fontSize: AppType.title2,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                          ),
                        ),
                        if (user.isOwner)
                          SettingsPill(tr('Propriétaire'),
                              color: AppColors.textPrimary),
                        if (isMe) SettingsPill(tr('Vous')),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        accountSummary(user),
                        user.otpEnabled
                            ? tr('Validation en deux étapes')
                            : tr('Sans code à la connexion'),
                      ].join(' · '),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                      ),
                    ),
                    if (created != null)
                      Text(
                        tr('Sur le serveur depuis le {0}',
                            [formatDay(created)]),
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.footnote,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final action in actions)
                  if (action == UserAction.delete)
                    TextButton(
                      onPressed: () => onAction(action),
                      style: TextButton.styleFrom(
                          foregroundColor: AppColors.error),
                      child: Text(tr('Supprimer le compte…')),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => onAction(action),
                      child: Text(switch (action) {
                        UserAction.childMode => tr('Mode enfant…'),
                        UserAction.guardians => tr('Parents…'),
                        UserAction.password =>
                          tr('Réinitialiser le mot de passe'),
                        UserAction.otp => tr('Réinitialiser les deux étapes'),
                        UserAction.transfer => tr('Transférer la propriété'),
                        _ => '',
                      }),
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Les droits d'un compte, en interrupteurs qu'on change sur place : rien
/// n'est envoyé avant « Enregistrer », qui n'apparaît qu'une fois quelque
/// chose changé.
class UserRightsCard extends StatefulWidget {
  const UserRightsCard({
    super.key,
    required this.user,
    required this.editable,
    required this.onSaved,
  });

  final User user;

  /// Faux pour le compte du propriétaire quand on ne l'est pas : ses droits se
  /// lisent sans se changer.
  final bool editable;
  final VoidCallback onSaved;

  @override
  State<UserRightsCard> createState() => _UserRightsCardState();
}

class _UserRightsCardState extends State<UserRightsCard> {
  late Permissions _permissions = widget.user.permissions;
  late Permissions _inviteGrants = widget.user.inviteGrants;
  bool _saving = false;
  String? _error;

  bool get _dirty =>
      !mapEquals(_permissions.toJson(), widget.user.permissions.toJson()) ||
      !mapEquals(_inviteGrants.toJson(), widget.user.inviteGrants.toJson());

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<ApiClient>().updateUserPermissions(
            widget.user.id,
            _permissions,
            inviteGrants: _inviteGrants,
          );
      if (!mounted) return;
      setState(() => _saving = false);
      showSettingsSnack(
          context, tr('Droits de {0} enregistrés.', [widget.user.username]));
      widget.onSaved();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = adminErrorText(e);
      });
    }
  }

  void _reset() => setState(() {
        _permissions = widget.user.permissions;
        _inviteGrants = widget.user.inviteGrants;
        _error = null;
      });

  @override
  Widget build(BuildContext context) {
    final fixed = widget.user.isOwner || widget.user.isChild;
    final editable = widget.editable && !fixed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsGroup(
          icon: Icons.verified_user_outlined,
          title: tr('Droits'),
          subtitle: widget.user.isOwner
              ? tr('Le propriétaire a tous les droits.')
              : widget.user.isChild
                  ? tr('Un profil enfant n’a aucun droit. Les siens '
                      'reviennent quand le mode enfant est retiré.')
                  : permissionsSummary(_permissions),
          trailing: !_dirty
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: _saving ? null : _reset,
                      child: Text(tr('Annuler')),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(
                          _saving ? tr('Enregistrement…') : tr('Enregistrer')),
                    ),
                  ],
                ),
          // Le propriétaire a tout, sans rien à changer : huit interrupteurs
          // allumés et figés ne diraient rien de plus que la ligne du titre.
          // Un profil enfant n'a rien : de même, tous éteints.
          children: fixed
              ? const []
              : [
                  SettingsSwitchTile(
                    title: tr('Administrateur'),
                    subtitle: tr('Coche tous les droits'),
                    value: _permissions.isAdmin,
                    onChanged: !editable
                        ? null
                        : (value) => setState(() {
                              _permissions = value
                                  ? Permissions.all
                                  : const Permissions(requestMedia: true);
                              if (!value) _inviteGrants = const Permissions();
                            }),
                  ),
                  for (final entry in permissionLabels)
                    SettingsSwitchTile(
                      title: tr(entry.$2),
                      value: readPermission(_permissions, entry.$1),
                      onChanged: !editable
                          ? null
                          : (granted) => setState(() {
                                _permissions = writePermission(
                                    _permissions, entry.$1, granted);
                                if (entry.$1 == 'invite_users' && !granted) {
                                  _inviteGrants = const Permissions();
                                }
                              }),
                    ),
                ],
        ),
        if (_error != null) SettingsBanner(_error!, tone: BannerTone.error),
        if (editable && _permissions.inviteUsers)
          PermissionSwitches(
            title: tr('Droits accordés par ses invitations'),
            footer: tr('C’est vous qui décidez ce que ses liens accordent : '
                'la personne qui invite ne choisit rien, elle ne peut '
                'donc pas se fabriquer un compte administrateur.'),
            value: _inviteGrants,
            locked: const {'manage_users'},
            onChanged: (key, granted) => setState(() {
              _inviteGrants = writePermission(_inviteGrants, key, granted);
            }),
          ),
      ],
    );
  }
}

/// Les appareils où un compte est connecté, qu'on peut déconnecter un par un.
class UserDevicesCard extends StatelessWidget {
  const UserDevicesCard({
    super.key,
    required this.username,
    required this.devices,
    required this.onRevoke,
    required this.maxRows,
    required this.onShowAll,
    this.error,
  });

  /// Les appareils montrés ici, les derniers vus d'abord ; les autres sont
  /// derrière « Tout voir ». À zéro, la carte ne dit que leur nombre.
  final int maxRows;

  /// Ouvre la page de tous les appareils, sur ce compte.
  final VoidCallback onShowAll;

  final String username;

  /// Null pendant le chargement.
  final List<ConnectedDevice>? devices;
  final ValueChanged<ConnectedDevice> onRevoke;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final devices = this.devices;
    return SettingsGroup(
      icon: Icons.devices_rounded,
      title: tr('Appareils de {0}', [username]),
      subtitle: devices == null || devices.isEmpty
          ? null
          : trPlural(devices.length, '{0} appareil connecté',
              '{0} appareils connectés'),
      trailing: devices == null || devices.length <= maxRows
          ? null
          : TextButton(onPressed: onShowAll, child: Text(tr('Tout voir'))),
      children: [
        if (error != null)
          SettingsBanner(error!, tone: BannerTone.error)
        else if (devices == null)
          const SettingsLoading()
        else if (devices.isEmpty)
          SettingsEmptyNote(tr('Aucun appareil connecté.'))
        else
          for (final device in devices.take(maxRows))
            SettingsTile(
              icon: deviceIconFor(device.client),
              title: device.displayName,
              subtitle: device.nowPlaying.isNotEmpty
                  ? tr('Regarde {0}', [device.nowPlaying])
                  : [
                      if (device.client.isNotEmpty) device.client,
                      relativeTime(device.lastSeenAt),
                    ].join(' · '),
              showChevron: false,
              trailing: TextButton(
                onPressed: () => onRevoke(device),
                child: Text(tr('Déconnecter')),
              ),
            ),
      ],
    );
  }
}
