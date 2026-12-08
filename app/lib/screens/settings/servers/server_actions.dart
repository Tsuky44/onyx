import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_account.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../services/server_registry.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../widgets/global/onyx_dialog.dart';
import '../add_server_screen.dart';
import '../servers_support.dart';
import '../widgets/settings_pick_dialog.dart';

/// Ce qu'on fait à un serveur de cet appareil, depuis le centre des serveurs.
///
/// Les mêmes gestes vivaient en double, dans la grille « Quel serveur ? » et
/// dans la liste des paramètres, chacune avec ses dialogues. Ils sont ici une
/// fois : l'écran ne fait que les appeler. Chaque action dit son issue par un
/// message et ne lève pas.
class ServerActions {
  ServerActions(this.context);

  final BuildContext context;

  ApiClient get _api => context.read<ApiClient>();
  AuthProvider get _auth => context.read<AuthProvider>();

  void _toast(String message, {bool error = false}) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? AppColors.error : null,
    ));
  }

  /// Un texte à saisir dans une fenêtre, ou nul si on l'a fermée.
  Future<String?> _ask({
    required String title,
    required String label,
    required String initial,
    String? hint,
    String? message,
    TextInputType? keyboard,
  }) async {
    final controller = TextEditingController(text: initial);
    final value = await showOnyxDialog<String>(
      context: context,
      builder: (ctx) => OnyxDialog(
        title: title,
        message: message,
        content: TvDeferredKeyboard(
          builder: (context, focusNode, canRequestFocus) => TextField(
            focusNode: focusNode,
            canRequestFocus: canRequestFocus,
            controller: controller,
            autofocus: true,
            keyboardType: keyboard,
            decoration: InputDecoration(labelText: label, hintText: hint),
            onSubmitted: (text) => Navigator.of(ctx).pop(text),
          ),
        ),
        actions: [
          OnyxDialogAction(
            label: tr('Annuler'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          OnyxDialogAction(
            label: tr('Enregistrer'),
            primary: true,
            onPressed: () => Navigator.of(ctx).pop(controller.text),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  /// Le nom affiché d'un serveur, pour chacun de ses comptes sur cet
  /// appareil : c'est le serveur qu'on renomme, pas la personne.
  Future<void> rename(ServerAccount server) async {
    final label = await _ask(
      title: tr('Nom du serveur'),
      label: tr('Nom affiché'),
      initial: server.label ?? '',
      hint: server.prettyHost,
    );
    if (label == null || !context.mounted) return;
    final registry = _api.servers;
    for (final account in registry.usersOf(server.id)) {
      await registry.rename(account.id, label);
    }
  }

  /// Change l'adresse d'un serveur, actif ou non : le jeton reste valable,
  /// c'est le serveur qui le connaît, pas l'adresse (ADR-0013). Rend le
  /// compte [server] à sa nouvelle place, son identifiant suivant l'adresse.
  Future<ServerAccount?> editAddress(ServerAccount server) async {
    final url = await _ask(
      title: tr('Adresse du serveur'),
      label: tr('Adresse du serveur'),
      initial: server.url,
      hint: 'http://192.168.1.10:8080',
      message: tr('Utile quand le serveur change d’adresse (IP '
          'locale, nom de domaine) : votre session est '
          'conservée.'),
      keyboard: TextInputType.url,
    );
    if (url == null || url.trim().isEmpty || !context.mounted) return null;
    final api = _api;
    final registry = api.servers;
    final username = server.username;
    try {
      for (final account in registry.usersOf(server.id)) {
        if (registry.active?.id == account.id) {
          await api.updateActiveServerUrl(url.trim());
        } else {
          await registry.updateUrl(account.id, url.trim());
        }
      }
      _toast(tr('Adresse du serveur enregistrée.'));
      final moved = ServerAccount.normalizeUrl(url.trim());
      return registry.accountById(ServerAccount.idFor(moved, username));
    } catch (_) {
      _toast(tr('Échec de l’enregistrement de l’adresse.'), error: true);
      return null;
    }
  }

  /// Désigne — ou libère — le serveur sur lequel l'app se remettra à chaque
  /// lancement. Un seul à la fois : c'est une place, pas une étiquette.
  Future<void> setStartup(ServerAccount account, {required bool on}) async {
    await _auth.setPrimaryServer(on ? account.id : null);
    _toast(on
        ? tr('L’app démarrera sur {0}.', [account.displayName])
        : tr('{0} n’est plus le serveur principal.', [account.displayName]));
  }

  /// Lie [account] à un autre compte de cet appareil, choisi dans une liste.
  Future<void> link(ServerAccount account) async {
    final api = _api;
    final candidates = linkCandidates(api, account);
    if (candidates.isEmpty) return;
    final chosen = await pickSettingsOption<String>(
      context,
      title: tr('Lier {0} à un compte', [account.username]),
      message: tr('Choisissez un autre de vos comptes. Les deux serveurs '
          'se transmettront votre progression, et chacun '
          'apparaîtra sur vos autres appareils. Les '
          'administrateurs des deux serveurs doivent accepter le '
          'lien une première fois.'),
      options: [
        for (final other in candidates)
          (other.id, '${other.username} · ${other.displayName}'),
      ],
    );
    if (chosen == null || !context.mounted) return;
    await linkAndReport(context, account.id, chosen);
  }

  Future<void> unlink(ServerAccount account, AccountLink link) async {
    try {
      await _api.unlinkAccount(account.id, link);
      _toast(tr('Compte dissocié. L’historique déjà partagé est conservé.'));
    } catch (e) {
      _toast(serverErrorText(e), error: true);
    }
  }

  /// Retire de cet appareil chaque compte du serveur de [server]. Rend vrai
  /// quand c'est fait.
  Future<bool> forget(ServerAccount server) async {
    final confirmed = await showOnyxConfirm(
      context,
      title: tr('Retirer {0} ?', [server.displayName]),
      message:
          tr('Ce serveur disparaît de cet appareil et il faudra retaper un '
              'mot de passe pour y revenir. Le compte lui-même n’est pas '
              'supprimé.'),
      confirmLabel: tr('Retirer'),
      destructive: true,
      icon: AppIcons.delete,
    );
    if (!confirmed || !context.mounted) return false;
    final auth = _auth;
    final ids = [
      for (final account in _api.servers.usersOf(server.id)) account.id,
    ];
    for (final id in ids) {
      await auth.forgetServer(id);
    }
    return true;
  }

  /// Le mot de passe, une fois, pour un serveur lié depuis un autre appareil
  /// (ADR-0017). Rend vrai quand il est désormais sur celui-ci.
  Future<bool> signInToLinked(AccountLink link) async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddServerScreen(
          initialUrl: link.url,
          initialUsername: link.remoteUsername,
          signIn: true,
        ),
      ),
    );
    return added == true;
  }

  Future<bool> addServer() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AddServerScreen()),
    );
    return added == true;
  }

  /// Les serveurs de cet appareil, un compte pour chacun : celui qui est
  /// actif quand on y est, sinon le premier du carnet.
  static List<ServerAccount> distinctServers(ServerRegistry registry) {
    final active = registry.active;
    final result = <ServerAccount>[];
    if (active != null) result.add(active);
    for (final account in registry.accounts) {
      if (result.any((kept) => ServerRegistry.sameServer(kept, account))) {
        continue;
      }
      result.add(account);
    }
    return result;
  }
}
