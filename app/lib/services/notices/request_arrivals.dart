import '../../l10n/tr.dart';
import '../../models/my_request.dart';
import 'notices.dart';
import 'server_bell_feed.dart';

/// Les demandes du compte devenues disponibles entre deux lectures de la
/// liste : [before] la précédente, [after] la nouvelle.
List<MyRequest> newlyAvailable(List<MyRequest> before, List<MyRequest> after) {
  String keyOf(MyRequest request) =>
      '${request.mediaType.name}:${request.tmdbId}';
  final previous = {
    for (final request in before) keyOf(request): request.status,
  };
  return [
    for (final request in after)
      if (request.status == MyRequestStatus.available &&
          previous.containsKey(keyOf(request)) &&
          previous[keyOf(request)] != MyRequestStatus.available)
        request,
  ];
}

/// Un titre demandé est arrivé : c'est la cloche qui le dit, sans geste
/// (ADR 2026-12-08-fytroz-notifications-ancrees-et-cloche). Une demande
/// absente de la lecture précédente ne compte pas : au premier passage,
/// tout ce qui est déjà là serait annoncé d'un coup. Un serveur qui garde la
/// cloche l'annonce lui-même.
void announceRequestArrivals(List<MyRequest> before, List<MyRequest> after) {
  if (ServerBellFeed.instance.supported) return;
  for (final request in newlyAvailable(before, after)) {
    Notices.announce(
      tr('{0} est disponible', [request.title]),
      detail: tr('Ta demande est arrivée sur le serveur.'),
      tone: NoticeTone.success,
    );
  }
}
