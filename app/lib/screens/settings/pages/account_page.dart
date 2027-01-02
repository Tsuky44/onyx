import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../account/account_board.dart';
import '../account/account_controller.dart';
import '../widgets/settings_ui.dart';

/// « Mon compte » : le profil, ce qu'il peut faire, et les appareils où il est
/// connecté. Voir l'ADR 2027-01-02-fytroz-mon-compte-en-tableau-de-bord.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  AccountController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // `select` ne s'appelle que depuis `build` : on écoute tout le compte, et le
    // contrôleur ne change que si ce droit change.
    final canShare = context.watch<AuthProvider>().permissions.shareMedia;
    final before = _controller;
    if (before != null && before.canShare == canShare) return;
    _controller =
        AccountController(context.read<ApiClient>(), canShare: canShare)
          ..load();
    before?.dispose();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller!;
    final server = context.select<AuthProvider, String?>(
        (auth) => auth.activeServer?.displayName);
    final wide = SettingsLayout.maybeOf(context)?.isWide ?? false;
    final board = ListenableBuilder(
      listenable: controller,
      builder: (context, _) => AccountBoard(controller: controller),
    );
    return SettingsPage(
      title: tr('Mon compte'),
      description: tr(
          'Votre profil sur {0}, ce qu’il peut faire et où il est connecté.',
          [server ?? tr('ce serveur')]),
      // Seule, hors de l'écran des paramètres, la page garde sa colonne.
      maxWidth: SettingsPage.cardsMaxWidth,
      fill: true,
      inlineDescription: true,
      onRefresh: controller.load,
      body: wide ? board : null,
      children: [if (!wide) board],
    );
  }
}
