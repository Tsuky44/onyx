import 'package:flutter/foundation.dart';

import '../../../../models/models.dart';
import '../user_rights.dart';

/// Les droits que [viewer] n'a pas lui-même : le serveur ne le laisse ni les
/// donner ni les retirer.
Set<String> rightsBeyond(User viewer) => {
      if (!viewer.isOwner)
        for (final (key, _) in permissionLabels)
          if (!readPermission(viewer.permissions, key)) key,
    };

/// Vrai pour un compte que [viewer] peut changer avec d'autres. Ni le
/// propriétaire, qui a tout, ni un enfant, qui n'a rien, ni un compte mieux doté
/// que le sien : le serveur refuserait tout le lot. Ni le sien, pour ne pas se
/// retirer l'administration en cochant toute la liste.
bool mayChangeWithOthers(User account, User viewer) =>
    !account.isOwner &&
    !account.isChild &&
    account.id != viewer.id &&
    !rightsBeyond(viewer)
        .any((key) => readPermission(account.permissions, key));

/// Les droits de plusieurs comptes pendant qu'on les change.
///
/// Un droit qu'on n'a pas touché reste ce qu'il est pour chacun : deux comptes
/// différents ne sont pas alignés parce qu'on leur donne un même droit.
@immutable
class BulkRightsDraft {
  const BulkRightsDraft(this.users, [this._choices = const {}]);

  final List<User> users;
  final Map<String, bool> _choices;

  /// Combien de ces comptes ont ce droit aujourd'hui.
  int holders(String key) =>
      users.where((user) => readPermission(user.permissions, key)).length;

  /// Ce que montre l'interrupteur : le choix fait, sinon allumé quand tous
  /// l'ont.
  bool isOn(String key) =>
      _choices[key] ?? (users.isNotEmpty && holders(key) == users.length);

  /// Combien de comptes changent sur ce droit.
  int changed(String key) => switch (_choices[key]) {
        null => 0,
        true => users.length - holders(key),
        false => holders(key),
      };

  /// Certains l'ont et pas d'autres, et on n'a rien décidé.
  bool isMixed(String key) =>
      _choices[key] == null && holders(key) > 0 && holders(key) < users.length;

  Set<String> get granted => _changedTo(true);
  Set<String> get revoked => _changedTo(false);
  bool get isEmpty => granted.isEmpty && revoked.isEmpty;

  Set<String> _changedTo(bool value) => {
        for (final entry in _choices.entries)
          if (entry.value == value && changed(entry.key) > 0) entry.key,
      };

  BulkRightsDraft toggle(String key) =>
      BulkRightsDraft(users, {..._choices, key: !isOn(key)});

  /// Tous les comptes avec exactement [rights], sauf les droits de [except].
  BulkRightsDraft matching(Permissions rights,
          {Set<String> except = const {}}) =>
      BulkRightsDraft(users, {
        for (final (key, _) in permissionLabels)
          if (!except.contains(key)) key: readPermission(rights, key),
      });

  /// Les mêmes choix pour d'autres comptes : en cocher un de plus n'efface pas
  /// ce qu'on vient de régler.
  BulkRightsDraft forUsers(List<User> users) =>
      BulkRightsDraft(users, _choices);
}
