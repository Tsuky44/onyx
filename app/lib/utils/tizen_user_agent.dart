/// Reconnaître un téléviseur Samsung (Tizen) et résoudre l'adresse serveur
/// par défaut sur le web empaqueté (`.wgt`).
///
/// Comme sur LG webOS (`webos_user_agent.dart`), le navigateur d'un téléviseur
/// Samsung s'annonce dans son agent utilisateur (« SMART-TV; LINUX; Tizen … »).
/// Un paquet `.wgt` autonome tourne en outre depuis une origine locale
/// (`file://` ou `widget://`), sur laquelle `Uri.base.origin` lève une
/// `StateError` en Dart : [webDefaultBaseUrl] garde donc le comportement
/// historique en `http(s)` et renvoie une chaîne vide dans un paquet local.
library;

final _tizen = RegExp(r'\btizen\b', caseSensitive: false);

bool isTizenUserAgent(String userAgent) => _tizen.hasMatch(userAgent);

/// Adresse serveur par défaut sur le web à partir de l'URL de la page.
///
/// Quand la page est servie par le serveur Onyx (`http://` ou `https://`), son
/// origine est déjà la racine d'API. Quand elle tourne depuis un paquet TV
/// autonome (`file://`, `widget://`), aucune adresse n'est préremplie :
/// l'utilisateur saisit celle de son serveur sur l'écran de connexion.
String webDefaultBaseUrl(Uri base) {
  final scheme = base.scheme.toLowerCase();
  if ((scheme == 'http' || scheme == 'https') && base.host.isNotEmpty) {
    return base.origin;
  }
  return '';
}
