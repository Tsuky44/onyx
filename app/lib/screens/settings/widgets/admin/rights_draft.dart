import 'package:flutter/foundation.dart';

import '../../../../models/models.dart';
import '../user_rights.dart';

/// Les droits d'un compte pendant qu'on les change, avant de les enregistrer.
///
/// Porte les deux règles que chaque écran de droits doit suivre : perdre le
/// statut d'administrateur laisse un compte ordinaire, qui peut demander des
/// médias, et perdre le droit d'inviter vide ce que ses liens accordaient.
@immutable
class RightsDraft {
  const RightsDraft(this.permissions, this.inviteGrants);

  RightsDraft.of(User user) : this(user.permissions, user.inviteGrants);

  final Permissions permissions;

  /// Ce que les invitations de ce compte accordent.
  final Permissions inviteGrants;

  RightsDraft withAdmin(bool admin) => admin
      ? RightsDraft(Permissions.all, inviteGrants)
      : const RightsDraft(Permissions(requestMedia: true), Permissions());

  RightsDraft withRight(String key, bool granted) => RightsDraft(
        writePermission(permissions, key, granted),
        key == 'invite_users' && !granted ? const Permissions() : inviteGrants,
      );

  RightsDraft withInviteGrant(String key, bool granted) =>
      RightsDraft(permissions, writePermission(inviteGrants, key, granted));

  /// Rien à enregistrer : ce sont les droits que le serveur connaît.
  bool matches(User user) =>
      mapEquals(permissions.toJson(), user.permissions.toJson()) &&
      mapEquals(inviteGrants.toJson(), user.inviteGrants.toJson());
}
