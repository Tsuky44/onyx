/// Une connexion qui reste ouverte vers le passage. Une app native et une page
/// web ne l'ouvrent pas de la même façon : seul ce fichier fait la différence.
library;

export 'link_socket_io.dart'
    if (dart.library.js_interop) 'link_socket_web.dart';
export 'link_socket_api.dart';
