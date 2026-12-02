import '../../../../models/models.dart';
import '../../../../models/server_account.dart';
import '../../../../services/api_client.dart';

/// Ce qui attend une décision d'un administrateur : les demandes d'accès, les
/// médias identifiés sans certitude, les invitations qui expirent dans la
/// journée.
///
/// Une seule lecture pour la carte « À traiter » d'Activité et pour les
/// pastilles de la barre latérale, qui comptent la même chose.
class AdminPending {
  const AdminPending({this.accessRequests, this.toReview, this.expiringInvites});

  /// Null : ce compte n'a pas le droit de le voir, ou le serveur n'a pas
  /// répondu. La ligne ou la pastille disparaît plutôt que d'afficher un faux
  /// zéro.
  final int? accessRequests;
  final int? toReview;
  final int? expiringInvites;

  bool get isEmpty =>
      (accessRequests ?? 0) == 0 &&
      (toReview ?? 0) == 0 &&
      (expiringInvites ?? 0) == 0;

  bool get isKnown =>
      accessRequests != null || toReview != null || expiringInvites != null;

  /// Une invitation encore ouverte qui ne le sera plus demain.
  static bool expiresSoon(Invitation invitation, DateTime now) =>
      invitation.isPending &&
      invitation.expiresAt != null &&
      invitation.expiresAt!.difference(now) < const Duration(days: 1);

  static Future<AdminPending> load(ApiClient api, Permissions p) async {
    Future<int?> count<T>(bool allowed, Future<List<T>> Function() fetch,
        [bool Function(T)? where]) async {
      if (!allowed) return null;
      try {
        final items = await fetch();
        return where == null ? items.length : items.where(where).length;
      } catch (_) {
        // Un compte qui ne se charge pas disparaît : la page qui le porte
        // affiche sa propre erreur quand on l'ouvre.
        return null;
      }
    }

    final now = DateTime.now();
    final results = await Future.wait<int?>([
      count<AccessRequest>(p.manageUsers, api.getAccessRequests),
      count<Media>(p.manageLibrary, api.getMediaReviewQueue),
      count<Invitation>(
        p.manageUsers || p.inviteUsers,
        api.getInvitations,
        (i) => expiresSoon(i, now),
      ),
    ]);
    return AdminPending(
      accessRequests: results[0],
      toReview: results[1],
      expiringInvites: results[2],
    );
  }
}
