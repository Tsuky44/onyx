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
  });

  final String url;
  final String p256dh;
  final String auth;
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

  /// Faux sans les services Google (Android), ou quand les notifications de
  /// l'app ne sont pas permises.
  Future<bool> isAvailable() async =>
      await _channel.invokeMethod<bool>('isAvailable') ?? false;

  /// Crée un canal de notifications, ou le renomme s'il existe. Sans effet sur
  /// iPhone, qui n'en a pas.
  Future<void> ensureChannel({
    required String id,
    required String name,
    required String description,
  }) => _channel.invokeMethod<void>('ensureChannel', {
    'id': id,
    'name': name,
    'description': description,
  });

  /// Abonne [account] pour la clé publique [vapid] de son serveur, et rend
  /// l'adresse à lui confier. À rejouer à chaque lancement : l'adresse peut
  /// changer.
  ///
  /// Seules les sortes [kinds] s'affichent. [bodyPattern] habille le texte
  /// (« {0} — sur Chez Paul »). Lève une [PlatformException] quand Google,
  /// Apple ou le relais ne répond pas.
  Future<PushAddress> subscribe({
    required String account,
    required String vapid,
    required Set<String> kinds,
    String? bodyPattern,
  }) async {
    final raw =
        await _channel.invokeMapMethod<String, String>('subscribe', {
          'account': account,
          'vapid': vapid,
          'kinds': kinds.toList(),
          'bodyPattern': bodyPattern,
        }) ??
        const {};
    return PushAddress(
      url: raw['url'] ?? '',
      p256dh: raw['p256dh'] ?? '',
      auth: raw['auth'] ?? '',
    );
  }

  /// Change ce que les comptes déjà abonnés affichent, sans leur serveur.
  Future<void> setKinds(Set<String> kinds) =>
      _channel.invokeMethod<void>('setKinds', {'kinds': kinds.toList()});

  Future<void> unsubscribe(String account) =>
      _channel.invokeMethod<void>('unsubscribe', {'account': account});

  /// Les comptes abonnés sur cet appareil.
  Future<Set<String>> accounts() async =>
      (await _channel.invokeListMethod<String>('accounts') ?? const []).toSet();

  /// Les demandes de [account] déjà annoncées par un message.
  Future<Set<int>> announced(String account) async =>
      (await _channel.invokeListMethod<int>('announced', {
                'account': account,
              }) ??
              const [])
          .toSet();
}
