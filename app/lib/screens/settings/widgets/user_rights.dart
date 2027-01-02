import '../../../l10n/tr.dart';
import '../../../models/models.dart';

/// Les droits d'administration, dans l'ordre où on les montre.
const permissionLabels = <(String, String)>[
  ('manage_settings', 'Gérer les paramètres du serveur'),
  ('manage_library', 'Gérer la bibliothèque (scans, métadonnées)'),
  ('manage_users', 'Gérer les utilisateurs'),
  ('delete_media', 'Supprimer des médias'),
  ('invite_users', 'Créer des invitations'),
  ('request_media', 'Demander des médias'),
  ('share_media', 'Partager des médias par lien public'),
];

bool readPermission(Permissions p, String key) => p.toJson()[key] == true;

Permissions writePermission(Permissions p, String key, bool value) {
  switch (key) {
    case 'manage_settings':
      return p.copyWith(manageSettings: value);
    case 'manage_library':
      return p.copyWith(manageLibrary: value);
    case 'manage_users':
      return p.copyWith(manageUsers: value);
    case 'delete_media':
      return p.copyWith(deleteMedia: value);
    case 'invite_users':
      return p.copyWith(inviteUsers: value);
    case 'request_media':
      return p.copyWith(requestMedia: value);
    case 'share_media':
      return p.copyWith(shareMedia: value);
  }
  return p;
}

/// Ce qu'un compte peut faire en une ligne : son âge et ses parents pour un
/// profil enfant, ses droits sinon.
String accountSummary(User user) {
  if (!user.isChild) return permissionsSummary(user.permissions);
  final parents = [for (final guardian in user.guardians) guardian.username];
  return [
    tr('Profil enfant, jusqu’à {0} ans', [user.childMaxAge]),
    if (parents.isNotEmpty) tr('géré par {0}', [parents.join(', ')]),
  ].join(' · ');
}

/// Les droits d'un compte en une ligne : « Administrateur », deux droits au
/// plus en toutes lettres, sinon leur nombre.
String permissionsSummary(Permissions p) {
  if (p.isAdmin) return tr('Administrateur');
  final granted = permissionLabels
      .where((entry) => readPermission(p, entry.$1))
      .map((entry) => tr(entry.$2))
      .toList();
  if (granted.isEmpty) return tr('Aucun droit');
  if (granted.length <= 2) return granted.join(' · ');
  return trPlural(granted.length, '{0} droit', '{0} droits');
}

/// Le rôle d'un compte sur une ligne de téléphone : [accountSummary] y passait
/// sur deux lignes dès le deuxième droit, et les lignes n'avaient plus la même
/// hauteur.
String accountShortSummary(User user, {required bool isMe}) {
  final role = _shortRole(user);
  return isMe ? '$role · ${tr('Vous')}' : role;
}

String _shortRole(User user) {
  if (user.isOwner) return tr('Propriétaire');
  if (user.isChild) return tr('Jusqu’à {0} ans', [user.childMaxAge]);
  if (user.permissions.isAdmin) return tr('Administrateur');
  final granted = [
    for (final (key, _) in permissionLabels)
      if (readPermission(user.permissions, key)) key,
  ];
  if (granted.isEmpty) return tr('Aucun droit');
  // Ce qu'ont la plupart des membres se dit en deux mots ; le reste se compte.
  if (granted.every((k) => k == 'request_media' || k == 'share_media')) {
    return [
      for (final key in granted)
        key == 'request_media' ? tr('Demander') : tr('Partager'),
    ].join(' · ');
  }
  return trPlural(granted.length, '{0} droit', '{0} droits');
}
