import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_account.dart';
import '../../../services/server_status_board.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../widgets/global/server_badge.dart';
import '../widgets/settings_ui.dart';

/// La colonne de gauche du centre des serveurs : les serveurs de l'appareil
/// avec leur état, puis ce qui reste « à finir » (demandes d'accès sans
/// réponse, serveurs liés pas encore ouverts ici), et l'ajout.
///
/// Les attentes étaient en bas de page, loin des serveurs : elles sont
/// maintenant juste sous eux, dans le même geste de lecture.
class ServerList extends StatelessWidget {
  const ServerList({
    super.key,
    required this.servers,
    required this.activeServer,
    required this.selectedId,
    required this.board,
    required this.usersOf,
    required this.pending,
    required this.elsewhere,
    required this.onSelect,
    required this.onAbandon,
    required this.onSignInToLinked,
    required this.onAdd,
  });

  /// Un compte par serveur.
  final List<ServerAccount> servers;
  final ServerAccount? activeServer;

  /// Le serveur dont la fiche est ouverte à côté ; nul quand la fiche
  /// s'ouvre en page (téléphone, téléviseur).
  final String? selectedId;
  final ServerStatusBoard board;
  final List<ServerAccount> Function(ServerAccount server) usersOf;
  final List<PendingAccessRequest> pending;
  final List<AccountLink> elsewhere;
  final ValueChanged<ServerAccount> onSelect;
  final ValueChanged<PendingAccessRequest> onAbandon;
  final ValueChanged<AccountLink> onSignInToLinked;
  final VoidCallback onAdd;

  String _people(ServerAccount server) {
    final users = usersOf(server);
    return users.length <= 1
        ? server.username
        : tr('{0} profils', [users.length]);
  }

  @override
  Widget build(BuildContext context) {
    final active = activeServer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: tr('Sur cet appareil'),
          children: [
            for (final server in servers)
              _ServerRow(
                server: server,
                here: active != null &&
                    usersOf(server).any((u) => u.id == active.id),
                selected: server.id == selectedId,
                status: board.statusOf(server.url),
                checking: board.isChecking(server.url),
                people: _people(server),
                onTap: () => onSelect(server),
              ),
          ],
        ),
        ServersToFinish(
          pending: pending,
          elsewhere: elsewhere,
          onAbandon: onAbandon,
          onSignInToLinked: onSignInToLinked,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: onAdd,
            icon: const Icon(AppIcons.add),
            label: Text(tr('Ajouter un serveur')),
          ),
        ),
      ],
    );
  }
}

/// Ce qui n'est pas encore sur cet appareil : une demande d'accès qui attend
/// un administrateur, un compte lié qu'on n'a pas encore ouvert ici. Sous la
/// liste d'un téléphone, sous les fiches d'un écran large.
class ServersToFinish extends StatelessWidget {
  const ServersToFinish({
    super.key,
    required this.pending,
    required this.elsewhere,
    required this.onAbandon,
    required this.onSignInToLinked,
  });

  final List<PendingAccessRequest> pending;
  final List<AccountLink> elsewhere;
  final ValueChanged<PendingAccessRequest> onAbandon;
  final ValueChanged<AccountLink> onSignInToLinked;

  @override
  Widget build(BuildContext context) {
    if (pending.isEmpty && elsewhere.isEmpty) return const SizedBox.shrink();
    return SettingsGroup(
      title: tr('À finir'),
      footer: tr('Un administrateur du serveur doit accepter. La réponse est '
          'récupérée toute seule, y compris après un redémarrage de '
          'l’app.'),
      children: [
        for (final request in pending)
          SettingsTile(
            icon: AppIcons.pending,
            iconColor: AppColors.warning,
            title: request.prettyHost,
            subtitle: tr('En attente · {0}', [request.username]),
            showChevron: false,
            trailing: IconButton(
              tooltip: tr('Abandonner'),
              icon: const Icon(AppIcons.close, size: 18),
              onPressed: () => onAbandon(request),
            ),
          ),
        for (final link in elsewhere)
          SettingsTile(
            icon: AppIcons.link,
            title: link.displayName,
            subtitle: tr('Lié à votre compte {0}, pas encore ici',
                [link.remoteUsername]),
            onTap: () => onSignInToLinked(link),
            showChevron: false,
            trailing: TextButton(
              onPressed: () => onSignInToLinked(link),
              child: Text(tr('Se connecter')),
            ),
          ),
      ],
    );
  }
}

/// Un serveur de la liste : sa pastille, son nom, son état et qui l'utilise.
/// Celui sur lequel on est porte « Ici » ; celui dont la fiche est ouverte
/// est éclairé.
class _ServerRow extends StatelessWidget {
  const _ServerRow({
    required this.server,
    required this.here,
    required this.selected,
    required this.status,
    required this.checking,
    required this.people,
    required this.onTap,
  });

  final ServerAccount server;
  final bool here;
  final bool selected;
  final ServerStatus? status;
  final bool checking;
  final String people;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final offline = status?.online == false;
    return Semantics(
      selected: selected,
      child: ColoredBox(
        color: selected ? AppColors.surfaceHover : Colors.transparent,
        child: SettingsTile(
          leading: ServerBadge(account: server, size: 34, dimmed: offline),
          title: server.displayName,
          subtitle: '${serverStatusText(status, checking: checking)} · $people',
          onTap: onTap,
          trailing:
              here ? SettingsPill(tr('Ici'), color: AppColors.success) : null,
        ),
      ),
    );
  }
}
