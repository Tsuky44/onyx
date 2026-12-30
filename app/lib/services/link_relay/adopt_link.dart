import '../../providers/auth_provider.dart';
import '../api_client.dart';
import '../tv_link.dart';

/// Ouvre sur cet écran la session qu'un téléphone vient de livrer.
///
/// Rend faux, sans rien changer, quand le serveur ne répond pas d'ici. Par le
/// réseau local la question ne se pose pas : le téléphone est à côté. Par le
/// passage, il a pu donner l'adresse qu'il utilise chez lui, qui n'existe pas
/// ailleurs, et l'écran s'ouvrirait sur une app vide.
Future<bool> adoptLink(
  TvLinkPayload payload, {
  required ApiClient api,
  required AuthProvider auth,
}) async {
  if (payload.viaRelay && !await api.scheme.answers(payload.serverUrl)) {
    return false;
  }
  // The address first: everything the session is good for lives on that
  // server, and adopting a session while the client still points somewhere
  // else would authenticate against the wrong host.
  await api.setConnection(payload.serverUrl);
  await auth.adoptPairedSession(token: payload.token, user: payload.user);
  return true;
}
