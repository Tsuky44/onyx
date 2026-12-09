import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_account.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../services/server_status_board.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/profile_disc.dart';
import '../../../widgets/global/server_badge.dart';
import '../../auth/add_user_flow.dart';
import '../../auth/switch_account_flow.dart';
import '../servers_support.dart';
import '../widgets/settings_pick_dialog.dart';
import '../widgets/settings_ui.dart';
import 'server_actions.dart';

/// La fiche d'un serveur de cet appareil : son état, son adresse, le
/// démarrage, les personnes qu'on y a, la progression partagée avec d'autres
/// comptes, et le retrait.
///
/// Tout ce qui était derrière le menu ⋮ d'une ligne ou le mode « Gérer » de la
/// grille est ici à découvert, une carte par sujet.
class ServerDetail extends StatelessWidget {
  const ServerDetail({
    super.key,
    required this.server,
    required this.board,
    required this.onMoved,
    required this.onRemoved,
    this.compact = false,
  });

  /// Une fiche parmi d'autres, côte à côte sur un écran large : une seule
  /// colonne, l'état, l'adresse et le démarrage réunis dans une carte
  /// « Connexion ». Sinon, la fiche seule en page, sur deux colonnes.
  final bool compact;

  /// Un compte du serveur, qui sert de repère.
  final ServerAccount server;
  final ServerStatusBoard board;

  /// L'adresse a changé : le compte a un nouvel identifiant.
  final ValueChanged<ServerAccount> onMoved;

  /// Le serveur a quitté l'appareil.
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final api = context.read<ApiClient>();
    final registry = api.servers;
    final users = registry.usersOf(server.id);
    final active = auth.activeServer;
    final activeHere = users.where((u) => u.id == active?.id).firstOrNull;
    // Le compte qui porte les réglages de démarrage : celui qu'on utilise
    // ici, sinon le repère.
    final own = activeHere ?? server;
    final startsHere = users.any((u) => auth.isPrimaryServer(u.id));
    final distinct = ServerActions.distinctServers(registry);
    final actions = ServerActions(context);
    final status = board.statusOf(server.url);

    final header = _Header(
      server: server,
      here: activeHere != null,
      startsHere: startsHere,
      busy: auth.isLoading,
      onRename: () => actions.rename(server),
      onOpen: () => openServer(context, server),
    );
    final statusTile = SettingsTile(
      leading: SizedBox.square(
        dimension: 34,
        child: Center(child: ServerStatusDot(status: status, size: 12)),
      ),
      title: serverStatusText(status, checking: board.isChecking(server.url)),
      subtitle: status?.version == null
          ? null
          : tr('Version {0}', [status!.version!]),
      showChevron: false,
      trailing: compact
          ? TextButton(
              onPressed: () => board.refresh([server.url], force: true),
              child: Text(tr('Réessayer')),
            )
          : null,
    );
    final startupTile = SettingsSwitchTile(
      icon: AppIcons.rating,
      title: tr('Ouvrir Onyx sur ce serveur'),
      subtitle: tr('S’il ne répond pas, Onyx vous demandera où aller.'),
      value: startsHere,
      onChanged: (on) => actions.setStartup(own, on: on),
    );
    final addressHint = tr('Utile quand le serveur change d’adresse (IP '
        'locale, nom de domaine) : votre session est conservée.');
    final profiles = SettingsGroup(
      title: tr('Profils sur cet appareil'),
      icon: AppIcons.switchUser,
      children: [
        for (final user in users)
          SettingsTile(
            leading: ProfileDisc(account: user, size: 34),
            title: user.username,
            subtitle: user.id == active?.id ? tr('Profil actif') : null,
            onTap: user.id == active?.id
                ? null
                : () => switchToAccount(context, user),
          ),
        SettingsTile(
          icon: AppIcons.add,
          title: tr('Ajouter un profil'),
          onTap: () => addUserAndSwitch(Navigator.of(context), auth, server),
        ),
      ],
    );
    final shared = _SharedProgress(users: users, actions: actions);
    final remove = distinct.length > 1
        ? SettingsGroup(
            children: [
              SettingsTile(
                icon: AppIcons.delete,
                title: tr('Retirer de cet appareil'),
                subtitle: tr('Le compte reste sur le serveur.'),
                destructive: true,
                onTap: () async {
                  if (await actions.forget(server)) onRemoved();
                },
              ),
            ],
          )
        : null;

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SettingsGroup(
            title: tr('Connexion'),
            icon: AppIcons.link,
            footer: addressHint,
            children: [
              statusTile,
              SettingsTile(
                title: server.url,
                subtitle: tr('Adresse'),
                showChevron: false,
                onTap: () => _editAddress(actions),
                trailing: TextButton(
                  onPressed: () => _editAddress(actions),
                  child: Text(tr('Modifier')),
                ),
              ),
              startupTile,
            ],
          ),
          profiles,
          shared,
          if (remove != null) remove,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SettingsCardColumns(
          columns: [
            [
              SettingsGroup(
                title: tr('État'),
                icon: AppIcons.info,
                trailing: TextButton(
                  onPressed: () => board.refresh([server.url], force: true),
                  child: Text(tr('Réessayer')),
                ),
                children: [statusTile],
              ),
              SettingsGroup(
                title: tr('Adresse'),
                icon: AppIcons.link,
                trailing: TextButton(
                  onPressed: () => _editAddress(actions),
                  child: Text(tr('Modifier')),
                ),
                footer: addressHint,
                children: [
                  SettingsTile(
                    title: server.url,
                    showChevron: false,
                    onTap: () => _editAddress(actions),
                  ),
                ],
              ),
              SettingsGroup(children: [startupTile]),
            ],
            [profiles, shared, if (remove != null) remove],
          ],
        ),
      ],
    );
  }

  Future<void> _editAddress(ServerActions actions) async {
    final moved = await actions.editAddress(server);
    if (moved != null) onMoved(moved);
  }
}

/// Le nom du serveur, son adresse, où l'on en est, et l'action principale :
/// y aller, ou changer de profil quand on y est.
class _Header extends StatelessWidget {
  const _Header({
    required this.server,
    required this.here,
    required this.startsHere,
    required this.busy,
    required this.onRename,
    required this.onOpen,
  });

  final ServerAccount server;
  final bool here;
  final bool startsHere;
  final bool busy;
  final VoidCallback onRename;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      child: Wrap(
        spacing: 20,
        runSpacing: 16,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ServerBadge(account: server, size: 56),
              const SizedBox(width: 16),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            server.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: AppType.title2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Renommer'),
                          icon: const Icon(AppIcons.edit, size: 18),
                          onPressed: onRename,
                        ),
                      ],
                    ),
                    Text(
                      server.prettyHost,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                      ),
                    ),
                    if (here || startsHere) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (here)
                            SettingsPill(tr('Vous êtes ici'),
                                color: AppColors.success),
                          if (startsHere)
                            SettingsPill(tr('Ouvert au démarrage'),
                                color: AppColors.warning),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          here
              ? OutlinedButton(
                  onPressed: busy ? null : onOpen,
                  child: Text(tr('Changer de profil')),
                )
              : FilledButton(
                  onPressed: busy ? null : onOpen,
                  child: Text(tr('Aller sur ce serveur')),
                ),
        ],
      ),
    );
  }
}

/// Les comptes d'autres serveurs auxquels ceux d'ici transmettent leur
/// progression (ADR-0017), et de quoi en ajouter ou en retirer.
///
/// Le menu disait « Lier un compte », le même mot que les serveurs liés de
/// l'administration : la carte dit ce que ça fait, partager sa progression.
class _SharedProgress extends StatelessWidget {
  const _SharedProgress({required this.users, required this.actions});

  final List<ServerAccount> users;
  final ServerActions actions;

  @override
  Widget build(BuildContext context) {
    final api = context.read<ApiClient>();
    final registry = api.servers;
    final shareable =
        users.where((u) => linkCandidates(api, u).isNotEmpty).toList();
    final several = users.length > 1;
    return SettingsGroup(
      title: tr('Progression partagée'),
      icon: AppIcons.sync,
      footer: tr('Ce que vous regardez ici est repris sur les comptes liés, '
          'et l’inverse.'),
      children: [
        for (final user in users)
          for (final link in registry.serverLinksFor(user.id))
            SettingsTile(
              icon: AppIcons.link,
              title: tr('{0} sur le serveur {1}',
                  [link.remoteUsername, link.displayName]),
              subtitle: [
                if (several) tr('Depuis {0}', [user.username]),
                if (!link.isActive) tr('En attente des administrateurs'),
              ].join(' · ').ifEmpty(null),
              showChevron: false,
              trailing: IconButton(
                tooltip: tr('Dissocier'),
                icon: const Icon(AppIcons.close, size: 18),
                onPressed: () => actions.unlink(user, link),
              ),
            ),
        if (shareable.isNotEmpty)
          SettingsTile(
            icon: AppIcons.add,
            title: tr('Partager avec un autre de mes comptes'),
            onTap: () => _share(context, shareable),
          )
        else if (users.every((u) => registry.serverLinksFor(u.id).isEmpty))
          SettingsTile(
            icon: AppIcons.info,
            title: tr('Aucun autre compte à lier'),
            subtitle: tr('Ajoutez un autre serveur pour partager votre '
                'progression avec lui.'),
            showChevron: false,
          ),
      ],
    );
  }

  /// Avec plusieurs personnes ici, on dit d'abord laquelle partage.
  Future<void> _share(
      BuildContext context, List<ServerAccount> shareable) async {
    var from = shareable.first;
    if (shareable.length > 1) {
      final chosen = await pickSettingsOptionFor(context, shareable);
      if (chosen == null) return;
      from = chosen;
    }
    await actions.link(from);
  }
}

extension on String {
  String? ifEmpty(String? fallback) => isEmpty ? fallback : this;
}

/// Quelle personne de ce serveur partage sa progression.
Future<ServerAccount?> pickSettingsOptionFor(
        BuildContext context, List<ServerAccount> users) =>
    pickSettingsOption<ServerAccount>(
      context,
      title: tr('Quel profil partage sa progression ?'),
      options: [for (final user in users) (user, user.username)],
    );
