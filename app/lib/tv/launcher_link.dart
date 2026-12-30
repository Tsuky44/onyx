import 'dart:convert';

import '../services/tv_link.dart';
import '../utils/app_platform.dart';
import '../utils/launch_address.dart';

/// La session que le lanceur LG a reçue d'un téléphone (`app/webos/link.js`).
///
/// Le lanceur ouvre l'app web du serveur, qui est une autre page : il ne peut
/// lui remettre la session que par l'adresse, `<serveur>/#link=…`. Elle est
/// retirée aussitôt lue, et rien de ce qui suit un « # » ne part au serveur.
///
/// Sur un téléviseur LG seulement : ailleurs, un lien piégé ouvrirait l'app sur
/// le compte de quelqu'un d'autre.
abstract final class LauncherLink {
  static const String _prefix = 'link=';

  static TvLinkPayload? _pending;

  /// Lit l'adresse de lancement. Avant la première image : Flutter prendrait
  /// ce fragment pour un écran à ouvrir.
  static void capture() {
    if (!AppPlatform.isWebOS || !Uri.base.fragment.startsWith(_prefix)) return;
    _pending = parse(Uri.base);
    forgetLaunchQuery();
  }

  /// La session, une seule fois.
  static TvLinkPayload? take() {
    final payload = _pending;
    _pending = null;
    return payload;
  }

  /// Le serveur est celui de la page : l'adresse n'en nomme pas d'autre.
  static TvLinkPayload? parse(Uri address) {
    final fragment = address.fragment;
    if (!fragment.startsWith(_prefix)) return null;
    try {
      final body = jsonDecode(utf8.decode(base64Url
          .decode(base64Url.normalize(fragment.substring(_prefix.length)))));
      if (body is! Map<String, dynamic>) return null;
      final path = address.path.replaceFirst(RegExp(r'/+$'), '');
      return TvLinkPayload.tryParse(
          {...body, 'server': '${address.origin}$path'});
    } on FormatException {
      // Une adresse abîmée : l'écran de connexion fait le reste.
      return null;
    }
  }
}
