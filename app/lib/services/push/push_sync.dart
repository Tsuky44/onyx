import 'package:flutter/foundation.dart';
import 'package:onyx_push/onyx_push.dart';

import '../../l10n/tr.dart';
import '../../models/push_offer.dart';
import '../../models/server_account.dart';
import 'live_downloads.dart';

/// Ce qu'un passage a donné.
class PushSyncResult {
  const PushSyncResult({
    required this.offered,
    required this.complete,
    this.following = const {},
  });

  /// Les sortes qu'au moins un serveur de l'appareil peut annoncer.
  final Set<String> offered;

  /// Les comptes dont le serveur tient les réglages, et sait joindre
  /// l'appareil : l'app n'a plus rien à relever pour eux.
  final Set<String> following;

  /// Faux quand un serveur, ou Google, n'a pas répondu : à refaire.
  final bool complete;
}

/// Met les abonnements de l'appareil d'accord avec ses comptes et ses
/// réglages : un abonnement par compte, pour la clé de son serveur.
class PushSync {
  const PushSync({
    required this.accounts,
    required this.offer,
    required this.save,
    required this.delete,
    this.current,
    this.signedOut = const {},
    this.bridge = const OnyxPush(),
  });

  final List<ServerAccount> Function() accounts;

  /// Null quand le serveur n'envoie rien ; lève quand il ne répond pas.
  final Future<PushOffer?> Function(ServerAccount account) offer;
  final Future<void> Function(
    ServerAccount account,
    PushAddress address,
    Set<String> kinds,
    bool followsAccount, {
    required bool isCurrent,
  }) save;
  final Future<void> Function(ServerAccount account) delete;

  /// Le compte ouvert dans l'app. Les autres serveurs apprennent qu'ils sont à
  /// l'arrière-plan : sans cela, trois comptes font trois idées pour ce soir, dont
  /// deux que l'accueil ne montre pas.
  final String? current;

  /// Les comptes déconnectés depuis peu : un administrateur peut encore leur
  /// proposer un nouveau mot de passe, et rien d'autre.
  final Set<String> signedOut;
  final OnyxPush bridge;

  Future<PushSyncResult> run(Set<String> kinds) async {
    final current = accounts();
    final subscribed = await bridge.accounts();
    for (final id in subscribed.difference({for (final a in current) a.id})) {
      if (signedOut.contains(id)) {
        await bridge.signOut(id);
      } else {
        await bridge.unsubscribe(id);
      }
    }
    // Ce qu'on vient de couper se tait tout de suite, même si son serveur est
    // hors de portée et continue d'envoyer.
    await bridge.setKinds(kinds);

    final results = await Future.wait(current.map((account) async {
      try {
        return (
          ok: true,
          account: account.id,
          offer: await _sync(
            account,
            kinds,
            subscribed: subscribed.contains(account.id),
            nameServer: current.length > 1,
          ),
        );
      } on Object catch (error) {
        // Rien n'est défait : l'abonnement d'avant vaut toujours, et le
        // relevé périodique (ADR-0077) couvre le reste.
        debugPrint('PushSync: ${account.prettyHost} remis à plus tard '
            '(${error.runtimeType})');
        return (ok: false, account: account.id, offer: null);
      }
    }));
    return PushSyncResult(
      offered: {for (final result in results) ...?result.offer?.kinds},
      following: {
        for (final result in results)
          if (result.offer?.followsAccount ?? false) result.account,
      },
      complete: results.every((result) => result.ok),
    );
  }

  Future<PushOffer?> _sync(
    ServerAccount account,
    Set<String> kinds, {
    required bool subscribed,
    required bool nameServer,
  }) async {
    final offered = await offer(account);
    final follows = offered?.followsAccount ?? false;
    if (offered == null || (kinds.isEmpty && !follows)) {
      if (offered != null) await delete(account);
      if (subscribed) await bridge.unsubscribe(account.id);
      return offered;
    }
    final address = await bridge.subscribe(
      account: account.id,
      vapid: offered.publicKey,
      kinds: follows ? const {OnyxPush.everyKind} : kinds,
      bodyPattern:
          nameServer ? tr('{0} — sur {1}', ['{0}', account.displayName]) : null,
      server: account.url,
      liveWords: LiveDownloads.words(),
    );
    await save(
      account,
      address,
      kinds,
      follows,
      isCurrent: current == null || current == account.id,
    );
    return offered;
  }
}
