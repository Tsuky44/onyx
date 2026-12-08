import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/server_account.dart';
import '../../services/server_status_board.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_type.dart';
import '../../tv/nav/tv_region.dart';
import 'account_menu_choice.dart';
import 'account_menu_row.dart';
import 'server_badge.dart';

/// La partie « serveurs » du menu du compte : repliée, une ligne qui dit sur
/// quel serveur on est ; dépliée, les autres serveurs de l'appareil avec leur
/// état, les demandes en attente, « Ajouter un serveur » et « Gérer les
/// serveurs ».
///
/// Repliée à l'ouverture : changer de personne reste le geste le plus
/// fréquent du menu (ADR-0126), et la liste des serveurs n'a pas à allonger
/// le menu de qui n'en a qu'un. Dépliée, elle remplace l'écran « Quel
/// serveur ? » : on voit avant de cliquer lequel répond.
class AccountMenuServers extends StatefulWidget {
  const AccountMenuServers({
    super.key,
    required this.active,
    required this.activeLabel,
    required this.others,
    required this.pending,
    required this.scale,
    required this.onChoice,
    this.board,
  });

  /// Le compte actif, dont le serveur fait la tête de la partie.
  final ServerAccount? active;

  /// « Maison · Administrateur » : le serveur et le rôle qu'on y a.
  final String? activeLabel;

  /// Les autres serveurs, un compte pour chacun.
  final List<ServerAccount> others;
  final List<PendingAccessRequest> pending;
  final double scale;
  final ValueChanged<AccountMenuChoice> onChoice;

  /// Le tableau des états ; celui de l'app quand il est nul.
  final ServerStatusBoard? board;

  @override
  State<AccountMenuServers> createState() => _AccountMenuServersState();
}

class _AccountMenuServersState extends State<AccountMenuServers> {
  bool _expanded = false;

  ServerStatusBoard get _board => widget.board ?? ServerStatusBoard.shared;

  void _toggle() {
    setState(() => _expanded = !_expanded);
    if (!_expanded) return;
    _board.refresh([
      if (widget.active case final active?) active.url,
      for (final other in widget.others) other.url,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.scale;
    final active = widget.active;
    final label = widget.activeLabel ?? tr('Serveurs');
    return ListenableBuilder(
      listenable: _board,
      builder: (context, _) => TvRegion.list(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AccountMenuRow(
              leading: active == null
                  ? null
                  : ServerBadge(account: active, size: 22 * s),
              icon: AppIcons.switchServer,
              label: label,
              semanticsLabel: tr('Serveurs · {0}', [label]),
              expanded: _expanded,
              scale: s,
              onSelect: _toggle,
              trailing: (color) => AnimatedRotation(
                turns: _expanded ? 0.5 : 0,
                duration: AppMotion.move(context, AppMotion.micro),
                curve: AppMotion.curve,
                child: Icon(AppIcons.expand, size: 16 * s, color: color),
              ),
            ),
            AnimatedSize(
              duration: AppMotion.move(context),
              curve: AppMotion.curve,
              alignment: Alignment.topCenter,
              child:
                  _expanded ? _body(s) : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(double s) {
    final board = _board;
    return Padding(
      padding: EdgeInsets.only(top: 2 * s),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final server in widget.others)
            AccountMenuRow(
              leading: ServerBadge(
                account: server,
                size: 30 * s,
                dimmed: board.statusOf(server.url)?.online == false,
              ),
              label: server.displayName,
              semanticsLabel: tr('Passer sur {0}', [server.displayName]),
              subtitle: ServerStatusLine(
                status: board.statusOf(server.url),
                checking: board.isChecking(server.url),
                suffix: server.username,
                fontSize: AppType.caption * s,
              ),
              scale: s,
              onSelect: () => widget.onChoice(AccountMenuServer(server)),
            ),
          for (final request in widget.pending)
            AccountMenuRow(
              icon: AppIcons.pending,
              label: request.prettyHost,
              subtitle: Text(
                tr('En attente d’un administrateur'),
                style: TextStyle(fontSize: AppType.caption * s),
              ),
              scale: s,
              onSelect: () => widget.onChoice(AccountMenuAction.manageServers),
            ),
          AccountMenuRow(
            icon: AppIcons.add,
            label: tr('Ajouter un serveur'),
            scale: s,
            onSelect: () => widget.onChoice(AccountMenuAction.addServer),
          ),
          AccountMenuRow(
            icon: AppIcons.settings,
            label: tr('Gérer les serveurs'),
            scale: s,
            onSelect: () => widget.onChoice(AccountMenuAction.manageServers),
          ),
        ],
      ),
    );
  }
}
