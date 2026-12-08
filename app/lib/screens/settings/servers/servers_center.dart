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
import '../widgets/settings_page.dart';
import 'server_actions.dart';
import 'server_detail.dart';
import 'server_list.dart';

/// Le centre des serveurs : la liste des serveurs de cet appareil et la fiche
/// de celui qu'on choisit.
///
/// Remplace deux écrans qui faisaient la même chose de deux façons (la grille
/// « Quel serveur ? » et sa mode « Gérer », la liste des paramètres et ses
/// menus ⋮). Sur un écran large, la fiche est à côté de la liste ; sur un
/// téléphone et un téléviseur, elle s'ouvre en page, pour que Haut et Bas
/// parcourent les réglages dans l'ordre (ADR-0121).
///
/// Basculer ne renégocie rien : chaque compte garde son jeton (ADR-0013). Les
/// liens entre comptes sont tenus par les serveurs (ADR-0017).
class ServersCenter extends StatefulWidget {
  const ServersCenter({super.key, this.board});

  /// Le tableau des états ; celui de l'app quand il est nul.
  final ServerStatusBoard? board;

  /// En dessous, la fiche s'ouvre en page plutôt qu'à côté de la liste.
  static const double sideBySideMinWidth = 820;

  @override
  State<ServersCenter> createState() => _ServersCenterState();
}

class _ServersCenterState extends State<ServersCenter> with OnScreenState {
  String? _selectedId;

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
        final selected = registry.accountById(_selectedId ?? '') ??
            (servers.isEmpty ? null : servers.first);
        final list = ServerList(
          servers: servers,
          activeServer: auth.activeServer,
          selectedId: sideBySide ? selected?.id : null,
          board: _board,
          usersOf: (server) => registry.usersOf(server.id),
          pending: auth.pendingAccessRequests,
          elsewhere: serversNotOnThisDevice(api),
          onSelect: (server) => sideBySide
              ? setState(() => _selectedId = server.id)
              : _openPage(server),
          onAbandon: (request) async {
            await auth.abandonAccessRequest(request);
            if (mounted) setState(() {});
          },
          onSignInToLinked: (link) async {
            if (await actions.signInToLinked(link) && mounted) setState(() {});
          },
          onAdd: () async {
            if (await actions.addServer() && mounted) setState(() {});
          },
        );
        if (!sideBySide || selected == null) return list;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 340, child: list),
            const SizedBox(width: 20),
            Expanded(
              child: ServerDetail(
                key: ValueKey(selected.id),
                server: selected,
                board: _board,
                onMoved: (moved) => setState(() => _selectedId = moved.id),
                onRemoved: () => setState(() => _selectedId = null),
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
