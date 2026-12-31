part of '../api_client.dart';

/// Les notifications instantanées, compte par compte, sur le client nu de
/// chacun comme [requestFeedOf] : l'appareil s'abonne à tous ses serveurs, pas
/// seulement à celui qui est à l'écran.
mixin _PushEndpoints {
  Future<Dio?> _accountClient(String id);

  /// Un serveur d'avant la route (404, 405), ou dont l'administrateur a coupé
  /// les notifications instantanées (501).
  static const Set<int> _noPush = {404, 405, 501};

  /// Ce que le serveur de [accountId] peut annoncer ; null quand il n'envoie
  /// rien. Lève quand il ne répond pas ou que la session a expiré.
  Future<PushOffer?> pushOfferOf(String accountId) => _withAccount(
        accountId,
        (client) async {
          try {
            final response = await client.get('/api/me/push');
            return PushOffer.tryParse(response.data);
          } on DioException catch (error) {
            if (_noPush.contains(error.response?.statusCode)) return null;
            rethrow;
          }
        },
      );

  /// Confie à ce serveur l'adresse où joindre l'appareil. [liveStart] : voir
  /// [PushAddress.liveStart]. [liveProgress] : l'appareil montre chaque
  /// pourcentage d'un téléchargement, et non un palier de temps en temps.
  /// [phone] : voir [PushAddress.phone].
  Future<void> savePushSubscription(
    String accountId, {
    required String endpoint,
    required String p256dh,
    required String auth,
    required String language,
    required Set<String> kinds,
    bool followsAccount = false,
    bool isCurrent = true,
    String? liveStart,
    bool liveProgress = false,
    String? phone,
  }) =>
      _withAccount(
        accountId,
        (client) => client.put('/api/me/push', data: {
          'endpoint': endpoint,
          'p256dh': p256dh,
          'auth': auth,
          'language': language,
          'kinds': kinds.toList(),
          // Cette app sait ouvrir « Nouveau mot de passe », même déconnectée.
          'password_reset': true,
          'current_account': isCurrent,
          if (liveStart != null) 'live_start': liveStart,
          'live_progress': liveProgress,
          // Une seule carte sur l'iPhone, avec toutes les demandes.
          'live_downloads': true,
          if (phone != null) 'phone': phone,
          if (followsAccount) ...{
            'follows_account': true,
            // L'heure de la personne : son silence de nuit se compte chez
            // elle, pas chez le serveur.
            'utc_offset': DateTime.now().timeZoneOffset.inMinutes,
          },
        }),
      );

  Future<void> deletePushSubscription(String accountId) =>
      _withAccount(accountId, (client) => client.delete<void>('/api/me/push'));

  Future<T> _withAccount<T>(
    String accountId,
    Future<T> Function(Dio client) call,
  ) async {
    final client = await _accountClient(accountId);
    if (client == null) throw StateError('Session expirée');
    try {
      return await call(client);
    } finally {
      client.close();
    }
  }
}
