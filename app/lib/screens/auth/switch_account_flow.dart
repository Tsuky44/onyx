import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/server_account.dart';
import '../../providers/auth_provider.dart';
import '../../services/server_registry.dart';
import '../../theme/app_colors.dart';
import 'user_choice_screen.dart';
import 'widgets/profile_pin_dialog.dart';

/// Passe sur [account] : une autre personne du même serveur, ou un autre
/// serveur. Rend vrai quand la session est désormais la sienne.
///
/// Le seul chemin des bascules en un geste (menu du compte, centre des
/// serveurs) : la pastille du menu passait par `switchServer` sans demander le
/// code d'un profil protégé, que « Qui regarde ? » exigeait. Un profil à code
/// ne s'ouvre qu'avec lui, sauf s'il est déjà ouvert.
///
/// Changer de serveur se signale par un message qui offre d'y revenir : la
/// bibliothèque entière change sous les yeux, un clic de travers ne doit pas
/// coûter un détour par les réglages.
Future<bool> switchToAccount(
    BuildContext context, ServerAccount account) async {
  final auth = context.read<AuthProvider>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final previous = auth.activeServer;
  if (previous?.id == account.id) return true;
  if (account.profileLocked && !await askProfilePin(context, account)) {
    return false;
  }
  final ok = await auth.switchServer(account.id);
  if (!ok) {
    messenger?.showSnackBar(SnackBar(
      content: Text(auth.errorMessage ?? tr('Bascule impossible.')),
      backgroundColor: AppColors.error,
    ));
    return false;
  }
  final changedServer =
      previous != null && !ServerRegistry.sameServer(previous, account);
  if (changedServer) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr('Vous êtes sur {0}.', [account.displayName])),
        action: SnackBarAction(
          label: tr('Revenir'),
          // On en vient : sa session était ouverte, son code n'a pas à être
          // redemandé.
          onPressed: () => auth.switchServer(previous.id),
        ),
      ));
  }
  return true;
}

/// Ouvre le serveur de [server] : directement quand on n'y a qu'une personne,
/// par « Qui regarde ? » quand on y en a plusieurs.
Future<void> openServer(BuildContext context, ServerAccount server) async {
  final auth = context.read<AuthProvider>();
  final users = auth.apiClient.servers.usersOf(server.id);
  if (users.length > 1) {
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
      builder: (_) => UserChoiceScreen(serverAccountId: server.id),
    ));
    return;
  }
  await switchToAccount(context, server);
}
