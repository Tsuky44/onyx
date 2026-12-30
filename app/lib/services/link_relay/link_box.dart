import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:pointycastle/export.dart';

/// Le passage entre un écran à connecter et un téléphone, quand ils ne peuvent
/// pas se parler directement (`link-relay/`, ADR du 2026-12-28).
///
/// Il ne sert que si le réseau local ne suffit pas : téléphone ailleurs, Wi-Fi
/// qui isole ses clients, ou téléviseur dont l'app est une page web et ne peut
/// donc rien recevoir.
abstract final class LinkRelay {
  /// Changé à la compilation pour essayer un passage local.
  static const String origin = String.fromEnvironment(
    'ONYX_LINK_RELAY',
    defaultValue: 'https://link.tsuky.ovh',
  );
}

/// Une boîte du passage : là où le téléphone dépose, et la clé qui ferme ce
/// qu'il dépose.
///
/// Les deux voyagent dans le QR, donc par l'image, et jamais par le passage :
/// il garde un message qu'il ne peut pas ouvrir.
class LinkBox {
  const LinkBox({required this.id, required this.key});

  final String id;

  /// AES-128, tirée pour ce seul écran.
  final Uint8List key;

  static const int _idLength = 16;
  static const int _keyLength = 16;
  static const int _nonceLength = 12;
  static const int _tagBits = 128;

  /// La forme du QR : l'identifiant puis la clé, d'un seul tenant.
  String get param =>
      _encode(Uint8List.fromList([...base64Url.decode('$id=='), ...key]));

  /// Lit [param]. Null pour tout ce qui n'en a pas exactement la forme.
  static LinkBox? parse(String? param) {
    if (param == null || param.length != 43) return null;
    final Uint8List bytes;
    try {
      bytes = base64Url.decode('$param=');
    } on FormatException {
      // Un QR qui n'est pas des nôtres.
      return null;
    }
    if (bytes.length != _idLength + _keyLength) return null;
    return LinkBox(
      id: _encode(Uint8List.sublistView(bytes, 0, _idLength)),
      key: Uint8List.sublistView(bytes, _idLength),
    );
  }

  Uri get depositUrl => Uri.parse('${LinkRelay.origin}/v1/boxes/$id');

  /// Ferme [letter] pour l'écran qui a la clé.
  Uint8List seal(Map<String, dynamic> letter) {
    final nonce = _randomBytes(_nonceLength);
    final sealed = _cipher(true, nonce)
        .process(Uint8List.fromList(utf8.encode(jsonEncode(letter))));
    return Uint8List.fromList([...nonce, ...sealed]);
  }

  /// Rend le message de [sealed], ou null s'il n'a pas été fermé avec cette
  /// clé pour cette boîte.
  Map<String, dynamic>? open(Uint8List sealed) {
    if (sealed.length <= _nonceLength + _tagBits ~/ 8) return null;
    try {
      final plain =
          _cipher(false, Uint8List.sublistView(sealed, 0, _nonceLength))
              .process(Uint8List.sublistView(sealed, _nonceLength));
      final letter = jsonDecode(utf8.decode(plain));
      return letter is Map<String, dynamic> ? letter : null;
    } on InvalidCipherTextException {
      // Déposé par quelqu'un qui n'a pas vu l'écran.
      return null;
    } on FormatException {
      // Bien fermé, mais ce n'est pas un message.
      return null;
    }
  }

  GCMBlockCipher _cipher(bool sealing, Uint8List nonce) =>
      GCMBlockCipher(AESEngine())
        ..init(
          sealing,
          AEADParameters(
            KeyParameter(key),
            _tagBits,
            nonce,
            Uint8List.fromList(utf8.encode(id)),
          ),
        );
}

/// La boîte vue de l'écran qui l'a ouverte, seul à savoir y attendre.
class HostedLinkBox {
  HostedLinkBox._(this._secret, this.box);

  factory HostedLinkBox.create() {
    final secret = _encode(_randomBytes(LinkBox._idLength));
    return HostedLinkBox._(
      secret,
      LinkBox(
        id: idOf(secret),
        key: _randomBytes(LinkBox._keyLength),
      ),
    );
  }

  final String _secret;
  final LinkBox box;

  /// Le condensé du secret : lire le QR permet de déposer, pas d'attendre à la
  /// place de l'écran. Le même calcul que `boxId` dans `link-relay/`.
  static String idOf(String secret) => _encode(Uint8List.fromList(
      sha256.convert(utf8.encode(secret)).bytes.sublist(0, LinkBox._idLength)));

  Uri get waitUrl => Uri.parse(
      '${LinkRelay.origin.replaceFirst('http', 'ws')}/v1/wait/$_secret');
}

String _encode(Uint8List bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List _randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(
      [for (var i = 0; i < length; i++) random.nextInt(256)]);
}
