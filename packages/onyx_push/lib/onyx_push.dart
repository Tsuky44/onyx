/// Le pont natif des notifications instantanées — voir l'ADR
/// 2026-12-24-tsuky-notifications-web-push-et-relais-iphone.
library;

import 'package:flutter/services.dart';

/// Où le serveur doit envoyer pour joindre cet appareil, et de quoi chiffrer
/// pour lui seul.
class PushAddress {
  const PushAddress({
    required this.url,
    required this.p256dh,
    required this.auth,
    this.liveStart,
    this.phone,
  });

  final String url;
  final String p256dh;
  final String auth;

  /// Par où le serveur lance une activité en direct sur l'iPhone, app fermée.
  /// Vide quand la personne n'en veut pas ; null quand l'appareil n'en a pas, ou
  /// n'a pas su la dire : le serveur garde alors celle d'avant.
  final String? liveStart;

  /// Le nom de ce téléphone pour ce serveur, le même pour tous les comptes que
  /// l'app y suit : il n'annonce alors une demande qu'une fois.
  final String? phone;
}

/// Une demande qui se télécharge, telle que la montre l'activité en direct de
/// l'iPhone.
class LiveDownload {
  const LiveDownload({
    required this.thread,
    required this.title,
    required this.poster,
    required this.backdrop,
    required this.steps,
    required this.progress,
    required this.step,
  });

  final String thread;
  final String title;

  /// L'adresse de l'affiche, et celle de l'image paysage.
  final String? poster;
  final String? backdrop;

  /// Le nom de chaque étape, et l'heure de celles qui sont passées.
  final List<(String, String?)> steps;
  final int progress;

  /// `download`, `stalled` ou `import`.
  final String step;
}

/// Une notification que la personne vient de toucher, ou l'un de ses boutons.
class PushTap {
  const PushTap({
    required this.account,
    required this.route,
    required this.action,
    required this.title,
    required this.thread,
    required this.mediaType,
    required this.tmdbId,
    required this.posterPath,
  });

  final String account;

  /// L'écran à ouvrir, tel que le serveur le nomme.
  final String route;

  /// Le bouton touché (`watch`, `approve`…) ; vide : la notification même.
  final String action;

  /// Le nom du film ou de la série, ou à défaut le titre de la notification.
  final String title;
  final String thread;
  final String mediaType;
  final int tmdbId;
  final String? posterPath;
}

/// Android et iPhone. Les messages reçus sont déchiffrés et affichés sans le
/// Dart, app ouverte ou fermée : par le module natif sur Android, par
/// l'extension `NotificationService` sur iPhone.
///
/// `account` est l'identifiant du compte sur l'appareil : chaque compte a son
/// abonnement, pour la clé de son serveur.
class OnyxPush {
  const OnyxPush();

  static const MethodChannel _channel = MethodChannel('onyx/push');

  /// La sorte qui les vaut toutes : le serveur du compte tient les réglages, et
  /// n'envoie que ce que la personne veut.
  static const String everyKind = '*';

  /// Faux sans les services Google (Android), ou quand les notifications de
  /// l'app ne sont pas permises.
  Future<bool> isAvailable() async =>
      await _channel.invokeMethod<bool>('isAvailable') ?? false;

  /// Crée un canal de notifications, ou le renomme s'il existe. Sans effet sur
  /// iPhone, qui n'en a pas. [silent] : ses notifications ne sonnent jamais.
  Future<void> ensureChannel({
    required String id,
    required String name,
    required String description,
    bool silent = false,
  }) => _channel.invokeMethod<void>('ensureChannel', {
    'id': id,
    'name': name,
    'description': description,
    'silent': silent,
  });

  /// Met une affiche en forme pour une notification que l'app affiche
  /// elle-même, comme celles des messages reçus : entière dans la vignette
  /// carrée et dans la grande image, qu'Android rognerait sinon. Null quand
  /// l'image est illisible. Android seulement.
  Future<({Uint8List icon, Uint8List picture})?> framePoster(
    Uint8List poster,
  ) async {
    final raw = await _channel.invokeMapMethod<String, Uint8List>(
      'framePoster',
      {'poster': poster},
    );
    final icon = raw?['icon'];
    final picture = raw?['picture'];
    if (icon == null || picture == null) return null;
    return (icon: icon, picture: picture);
  }

  /// Abonne [account] pour la clé publique [vapid] de son serveur, et rend
  /// l'adresse à lui confier. À rejouer à chaque lancement : l'adresse peut
  /// changer.
  ///
  /// Seules les sortes [kinds] s'affichent. [bodyPattern] habille le texte
  /// (« {0} — sur Chez Paul ») des messages dont le serveur demande qu'on le
  /// nomme (`name_server`). [server] et [liveWords] servent aux activités en
  /// direct que le serveur lance sur un iPhone, app fermée : où lui répondre, et
  /// les mots de la carte : un par étape ([LiveDownload.step], `ready`, `failed`),
  /// plus `arrival`, `stale` et `more`. Lève une [PlatformException]
  /// quand Google, Apple ou le relais ne répond pas.
  Future<PushAddress> subscribe({
    required String account,
    required String vapid,
    required Set<String> kinds,
    String? bodyPattern,
    String? server,
    Map<String, String> liveWords = const {},
  }) async {
    final raw =
        await _channel.invokeMapMethod<String, String>('subscribe', {
          'account': account,
          'vapid': vapid,
          'kinds': kinds.toList(),
          'bodyPattern': bodyPattern,
          'server': server,
          'liveWords': liveWords,
        }) ??
        const {};
    return PushAddress(
      url: raw['url'] ?? '',
      p256dh: raw['p256dh'] ?? '',
      auth: raw['auth'] ?? '',
      liveStart: raw['liveStart'],
      phone: raw['phone'],
    );
  }

  /// Change ce que les comptes déjà abonnés affichent, sans leur serveur. Un
  /// compte abonné à [everyKind] garde tout.
  Future<void> setKinds(Set<String> kinds) =>
      _channel.invokeMethod<void>('setKinds', {'kinds': kinds.toList()});

  /// Garde l'abonnement d'un compte déconnecté pour une seule sorte,
  /// `password_reset` : un administrateur peut encore lui proposer un nouveau
  /// mot de passe. [subscribe] lui rend tout quand il se reconnecte.
  Future<void> signOut(String account) =>
      _channel.invokeMethod<void>('signOut', {'account': account});

  Future<void> unsubscribe(String account) =>
      _channel.invokeMethod<void>('unsubscribe', {'account': account});

  /// Les comptes abonnés sur cet appareil.
  Future<Set<String>> accounts() async =>
      (await _channel.invokeListMethod<String>('accounts') ?? const []).toSet();

  /// Appelle [onTap] quand une notification vient d'être touchée, app ouverte.
  /// [takeTap] dit laquelle.
  void listen(void Function() onTap) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'tapped') onTap();
    });
  }

  /// La dernière notification touchée, rendue une seule fois : celle qui a
  /// lancé l'app, ou celle qu'annonce [listen].
  Future<PushTap?> takeTap() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('takeTap');
    if (raw == null) return null;
    String text(String key) => raw[key] as String? ?? '';
    return PushTap(
      account: text('account'),
      route: text('route'),
      action: text('action'),
      title: text('title'),
      thread: text('thread'),
      mediaType: text('media_type'),
      tmdbId: raw['tmdb_id'] as int? ?? 0,
      posterPath: raw['poster_path'] as String?,
    );
  }

  /// Suit les téléchargements de [account] sur l'écran verrouillé et dans la
  /// Dynamic Island d'un iPhone, app à l'écran : une seule carte pour tous.
  /// Rend l'adresse à confier au serveur, qui la fera avancer ; null quand il
  /// l'a déjà, ou quand l'iPhone n'en veut pas.
  Future<String?> startLive({
    required String account,
    required List<LiveDownload> downloads,
  }) => _channel.invokeMethod<String>('startLive', {
    'account': account,
    'downloads': [
      for (final download in downloads)
        {
          'thread': download.thread,
          'title': download.title,
          'poster': download.poster,
          'backdrop': download.backdrop,
          'steps': [
            for (final (label, at) in download.steps)
              {'label': label, 'at': at},
          ],
          'progress': download.progress,
          'step': download.step,
        },
    ],
  });

  /// Retire la carte de [account], dont plus rien ne se télécharge.
  Future<void> clearLive(String account) =>
      _channel.invokeMethod<void>('clearLive', {'account': account});

  /// Les demandes de [account] déjà annoncées par un message.
  Future<Set<int>> announced(String account) async =>
      (await _channel.invokeListMethod<int>('announced', {
                'account': account,
              }) ??
              const [])
          .toSet();
}
