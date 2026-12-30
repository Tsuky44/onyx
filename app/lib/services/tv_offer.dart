import 'link_relay/link_box.dart';

/// A server pairing link, as shown by the web and desktop sign-in screens:
/// `<server>/?tv=CODE`.
///
/// Only the code is acted on, and only against the server this phone is
/// signed in to — approving never sends anything to the address in the link.
class PairingLink {
  final String code;

  /// The server that issued the code, for telling the user when it is not the
  /// one this phone is on.
  final String? origin;

  const PairingLink({required this.code, this.origin});

  static PairingLink? parse(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    final code = (uri.queryParameters['tv'] ?? '')
        .toUpperCase()
        .replaceAll(RegExp('[^A-Z0-9]'), '');
    if (code.length != 8) return null;
    return PairingLink(
      code: code,
      origin: uri.host.isEmpty ? null : uri.origin,
    );
  }
}

/// A direct-linking offer, as read out of the QR code of a television or of a
/// computer's sign-in screen.
class TvOffer {
  /// Where to deliver, in the order to try them: the address the QR points at,
  /// then the other addresses the device listed for itself. Empty for a screen
  /// that cannot listen, such as a Samsung television.
  final List<Uri> endpoints;
  final String code;
  final String? deviceName;

  /// Where to leave the session when nothing local answers. Null on a screen
  /// whose app predates the relay.
  final LinkBox? box;

  const TvOffer({
    required this.endpoints,
    required this.code,
    this.deviceName,
    this.box,
  });

  static final RegExp _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

  /// Reads `http://<device>:<port>/link?c=<code>&n=<name>[&a=<ip>,<ip>][&r=<box>]`
  /// or `https://<relay>/#r=<box>&n=<name>`, and rejects anything else — this
  /// screen posts a live session to whatever it is given, so a QR that is not
  /// one of ours must not be followed.
  static TvOffer? parse(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.hasFragment) return _parseRelayed(uri);
    if (uri.scheme != 'http') return null;
    if (uri.path != '/link') return null;
    if (!uri.hasPort) return null;

    final code = uri.queryParameters['c'];
    if (code == null || code.isEmpty) return null;

    final endpoint = Uri(
      scheme: 'http',
      host: uri.host,
      port: uri.port,
      path: '/link',
    );
    // Bare IPv4 literals only, on the same port and path: the list widens where
    // the session may be sent, so it gets no room to name anything else.
    final alternates = (uri.queryParameters['a'] ?? '')
        .split(',')
        .where((address) => _ipv4.hasMatch(address) && address != uri.host)
        .take(3);
    return TvOffer(
      endpoints: [
        endpoint,
        for (final address in alternates) endpoint.replace(host: address),
      ],
      code: code,
      deviceName: _name(uri.queryParameters['n']),
      box: LinkBox.parse(uri.queryParameters['r']),
    );
  }

  /// L'adresse doit être celle du passage : le dépôt y part toujours, mais un
  /// QR qui en nomme une autre n'est pas des nôtres.
  static TvOffer? _parseRelayed(Uri uri) {
    if (uri.origin != LinkRelay.origin) return null;
    final Map<String, String> fields;
    try {
      fields = Uri.splitQueryString(uri.fragment);
    } on FormatException {
      // Des octets qui ne sont pas du texte : le QR d'autre chose.
      return null;
    }
    final box = LinkBox.parse(fields['r']);
    if (box == null) return null;
    return TvOffer(
      endpoints: const [],
      code: '',
      deviceName: _name(fields['n']),
      box: box,
    );
  }

  /// Un nom écrit par l'autre écran : assez court pour la confirmation.
  static String? _name(String? raw) {
    final name = raw?.trim() ?? '';
    if (name.isEmpty) return null;
    return name.length > 64 ? name.substring(0, 64) : name;
  }
}
