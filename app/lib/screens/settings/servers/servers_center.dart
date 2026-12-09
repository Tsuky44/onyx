import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_account.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../services/notices/notices.dart';
import '../../../services/server_status_board.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/on_screen.dart';
import '../servers_support.dart';
import '../../../theme/app_icons.dart';
import '../widgets/settings_ui.dart';
import 'server_actions.dart';
import 'server_detail.dart';
import 'server_list.dart';

/// Le centre des serveurs : la liste des serveurs de cet appareil et la fiche
/// de celui qu'on choisit.
///
/// Remplace deux écrans qui faisaient la même chose de deux façons (la grille
/// « Quel serveur ? » et sa mode « Gérer », la liste des paramètres et ses
/// menus ⋮). Sur un écran large, chaque serveur a sa fiche, côte à côte, sans
/// liste à côté (ADR 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur) :
/// une liste et une seule fiche laissaient l'écran à moitié vide. Sur un
/// téléphone et un téléviseur, la liste reste et la fiche s'ouvre en page,
/// pour que Haut et Bas parcourent les réglages dans l'ordre (ADR-0121).
///
/// Basculer ne renégocie rien : chaque compte garde son jeton (ADR-0013). Les
/// liens entre comptes sont tenus par les serveurs (ADR-0017).
class ServersCenter extends StatefulWidget {
  const ServersCenter({super.key, this.board});

  /// Le tableau des états ; celui de l'app quand il est nul.
  final ServerStatusBoard? board;

  /// En dessous, la liste revient et la fiche s'ouvre en page.
  static const double sideBySideMinWidth = 820;

  @override
  State<ServersCenter> createState() => _ServersCenterState();
}

class _ServersCenterState extends State<ServersCenter> with OnScreenState {
  /// Le sondage des demandes en attente pendant que l'écran est vu : c'est
  /// exactement le moment où quelqu'un regarde si on lui a répondu.
  Timer? _poll;
  bool _checking = false;

  ServerStatusBoard get _board => widget.board ?? ServerStatusBoard.shared;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshLinks());
  }

  @override
  void didChangeOnScreen(bool onScreen) {
    _poll?.cancel();
    _poll = null;
    if (!onScreen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkPending());
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _checkPending());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refreshLinks() async {
    await context.read<ApiClient>().refreshAccountLinks();
    if (mounted) setState(() {});
  }

  Future<void> _checkPending() async {
    if (_checking || !mounted) return;
    final auth = context.read<AuthProvider>();
    if (auth.pendingAccessRequests.isEmpty) return;
    _checking = true;
    final before = auth.pendingAccessRequests.length;
    await auth.refreshAccessRequests();
    _checking = false;
    if (!mounted || auth.pendingAccessRequests.length == before) return;
    // Le sondage, pas un geste : la réponse va dans la cloche.
    Notices.announce(tr('Une demande d’accès a reçu une réponse.'));
  }

  Future<void> _openPage(ServerAccount server) => Navigator.of(context).push(
        MaterialPageRoute(
            builder: (_) =>
                ServerDetailPage(server: server, board: widget.board)),
      );

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final api = context.read<ApiClient>();
    final registry = api.servers;
    final servers = ServerActions.distinctServers(registry);
    _board.refresh([for (final server in servers) server.url]);
    final actions = ServerActions(context);
    final sideBySideAllowed = !TvScope.of(context);

    return ListenableBuilder(
      listenable: _board,
      builder: (context, _) => LayoutBuilder(builder: (context, constraints) {
        final sideBySide = sideBySideAllowed &&
            constraints.maxWidth >= ServersCenter.sideBySideMinWidth;
        final toFinish = ServersToFinish(
          pending: auth.pendingAccessRequests,
          elsewhere: serversNotOnThisDevice(api),
          onAbandon: (request) async {
            await auth.abandonAccessRequest(request);
            if (mounted) setState(() {});
          },
          onSignInToLinked: (link) async {
            if (await actions.signInToLinked(link) && mounted) setState(() {});
          },
        );
        Future<void> add() async {
          if (await actions.addServer() && mounted) setState(() {});
        }

        if (!sideBySide) {
          return ServerList(
            servers: servers,
            activeServer: auth.activeServer,
            selectedId: null,
            board: _board,
            usersOf: (server) => registry.usersOf(server.id),
            pending: toFinish.pending,
            elsewhere: toFinish.elsewhere,
            onSelect: _openPage,
            onAbandon: toFinish.onAbandon,
            onSignInToLinked: toFinish.onSignInToLinked,
            onAdd: add,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsCardColumns(
              minColumnWidth: SettingsPage.userColumnMinWidth,
              columns: [
                for (final server in servers)
                  [
                    ServerDetail(
                      key: ValueKey(server.id),
                      server: server,
                      board: _board,
                      compact: true,
                      onMoved: (_) => setState(() {}),
                      onRemoved: () => setState(() {}),
                    ),
                  ],
              ],
            ),
            toFinish,
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: add,
                icon: const Icon(AppIcons.add),
                label: Text(tr('Ajouter un serveur')),
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// La fiche d'un serveur en page, pour un téléphone et un téléviseur.
class ServerDetailPage extends StatefulWidget {
  const ServerDetailPage({super.key, required this.server, this.board});

  final ServerAccount server;
  final ServerStatusBoard? board;

  @override
  State<ServerDetailPage> createState() => _ServerDetailPageState();
}

class _ServerDetailPageState extends State<ServerDetailPage> {
  late String _id = widget.server.id;

  @override
  Widget build(BuildContext context) {
    context.watch<AuthProvider>();
    final registry = context.read<ApiClient>().servers;
    final server = registry.accountById(_id) ?? widget.server;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(server.displayName)),
      body: SettingsPage(
        title: server.displayName,
        description: server.prettyHost,
        children: [
          ListenableBuilder(
            listenable: widget.board ?? ServerStatusBoard.shared,
            builder: (context, _) => ServerDetail(
              server: server,
              board: widget.board ?? ServerStatusBoard.shared,
              onMoved: (moved) => setState(() => _id = moved.id),
              onRemoved: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}
