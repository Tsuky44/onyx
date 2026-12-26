/// Ce qu'un serveur propose en notifications instantanées
/// (`GET /api/me/push`, contract/push_key.json).
class PushOffer {
  const PushOffer({
    required this.publicKey,
    required this.kinds,
    this.followsAccount = false,
  });

  /// Une demande d'un autre compte, pour qui administre le serveur.
  static const String newRequest = 'new_request';

  /// Le sort d'une demande du compte : acceptée, refusée ou disponible.
  static const String requestUpdate = 'request_update';

  /// Un film à regarder ce soir, une fois par jour.
  static const String tonightIdea = 'tonight_idea';

  /// La clé avec laquelle le serveur signe ses envois : l'appareil s'abonne
  /// pour elle seule.
  final String publicKey;

  /// Ce que ce serveur peut annoncer tel qu'il est réglé.
  final Set<String> kinds;

  /// Le serveur tient les réglages de notifications du compte : l'appareil
  /// s'abonne à tout, et c'est lui qui trie.
  final bool followsAccount;

  static PushOffer? tryParse(dynamic data) {
    if (data is! Map) return null;
    final key = data['public_key'];
    if (key is! String || key.isEmpty) return null;
    final kinds = data['kinds'];
    return PushOffer(
      publicKey: key,
      kinds: kinds is List ? kinds.whereType<String>().toSet() : const {},
      followsAccount: data['follows_account'] == true,
    );
  }
}
