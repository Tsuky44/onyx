# Mon compte montre le vrai compte, et son profil se modifie : image, nom, code

- **Statut :** accepté. Testé en Go (`server/handlers/account_profile_test.go`,
  `server/database/account_creation_test.go`) et en Dart (`app/test/profile_lock_test.dart`) ;
  les écrans n'ont pas encore été vus tourner sur une télévision.
- **Date :** 2026-12-02
- **Portée :**
  - Maquette retenue : page « V4 · Mes stats et Mon compte » de la maquette « Onyx · Refonte des
    paramètres (utilisateur) ».
  - Serveur : migration 37 (`users.created_at`, `users.profile_pin`, déclencheur
    `users_created_at`), `handlers/account_profile.go`, `handlers/usernames.go`,
    `handlers/permissions.go`, `models/models.go`, capacité `account_profile`, `contract/ping.json`
    et `contract/mediahub/*.json` (champs ajoutés).
  - App : `models/user.dart`, `models/server_account.dart`, `services/server_registry.dart`,
    `services/api/avatars.dart`, `providers/auth_provider.dart`, `screens/auth/` (`avatar_photo_pick.dart`,
    `widgets/profile_pin_pad.dart`, `widgets/profile_pin_dialog.dart`, `widgets/profile_tile.dart`,
    `user_choice_screen.dart`), `screens/settings/` (`pages/account_page.dart`,
    `pages/my_stats_page.dart`, `widgets/account_profile_card.dart`, `widgets/account_cards.dart`,
    `widgets/edit_profile_dialog.dart`, `widgets/otp_security_group.dart`,
    `widgets/my_stats/my_top_titles.dart`, `widgets/stats_charts.dart`, `widgets/settings_page.dart`).

## Contexte

Après le passage des paramètres en cartes (ADR 2026-12-01-tsuky-parametres-en-cartes), « Mon compte »
disait peu du compte : un nom, un rôle, et deux boutons. On ne pouvait y changer que le mot de passe ;
l'image se changeait depuis « Qui regarde ? », le nom pas du tout (ADR-0090 : « aucune route ne
renomme un compte »), et rien ne disait ce que le compte avait le droit de faire. ADR-0078 avait
écarté un verrou par profil, « une autre décision ».

## Décision

1. **« Modifier le profil »** réunit l'image (galerie, photo, initiale), le nom et le code du profil,
   enregistrés d'un coup. Le nom et le code n'apparaissent que si le serveur les connaît : il le dit
   en envoyant `profile_locked` avec le compte (`User.canEditProfile`), et `/api/ping` annonce
   `account_profile`.
2. **Le nom se change** (`PUT /api/me/username`). L'id reste le lien (ADR-0090 tient toujours) : les
   sessions, les liens et MediaHub suivent l'id, pas le nom. Le nom sert aussi d'identifiant de
   connexion, et la fenêtre le dit. Sur l'appareil, `ServerAccount.id` ne change pas avec le nom
   (`rememberProfile`), et `remember` retrouve un compte renommé par son numéro sur ce serveur, pour
   ne pas en faire un deuxième au login suivant.
3. **Le code du profil** : quatre chiffres, haché par bcrypt dans `users.profile_pin`, vérifié par le
   serveur (`POST /api/me/profile-pin/verify`, cinq mauvais codes par compte puis `429`, en plus du
   limiteur par adresse). « Qui regarde ? » le demande avant d'ouvrir le profil, sur un pavé qui se
   tape au doigt, à la souris et à la télécommande. **Ce n'est pas une authentification** : le jeton
   de chaque profil est déjà sur l'appareil (ADR-0078). Le code garde un enfant hors du profil d'un
   parent sur la télévision du salon ; qui veut plus se déconnecte. Contredit la dernière phrase
   d'ADR-0078 parce qu'une famille l'a demandé, et que le jeton n'en devient pas moins gardé.
4. **Un profil à code n'est jamais ouvert d'office** : la personne par défaut (l'étoile, ADR-0078)
   qui a un code fait reposer la question « Qui regarde ? ». Hors ligne, le code ne peut pas être
   vérifié et le profil ne s'ouvre pas.
5. **Le compte sait le jour de sa création** (`users.created_at`, posé par un déclencheur pour que
   toute façon de créer un compte le date). Les comptes plus anciens prennent le jour de leur plus
   vieille trace (invitation utilisée, première lecture, session) ; sans trace, pas de date, et
   l'app n'écrit rien plutôt que d'inventer.
6. **Mon compte est une seule page, sans onglets.** Le profil a sa rangée à lui, aussi basse que
   son contenu (pastille et crayon, rôle, « sur Onyx depuis », les trente derniers jours qui mènent
   à Mes stats) ; à côté de la carte Sécurité, il prenait sa hauteur et restait à moitié vide.
   Suivent les appareils (quatre, celui-ci en tête, puis « Afficher plus ») et Sécurité (mot de
   passe et validation en deux étapes), les liens de partage (trois liens actifs, qu'on coupe
   d'ici) et la synchro Emby, puis « Ce que je peux faire », l'ajout d'un appareil et la session.
   Les onglets Profil, Synchro Emby et Liens de partage disparaissent avec leurs adresses
   (`SettingsSections.emby`, `.shares`) : la page entière d'Emby ou des liens s'ouvre en sous-page
   depuis sa carte, qui se relit au retour.
7. **Mes stats** suit la maquette : la période au bout du titre, six chiffres sur une rangée, le
   graphique en blanc et gris avec sa moyenne en pointillé (l'accent reste au focus, comme dans le
   graphique de l'administration, qui partage ce widget), les titres les plus regardés en
   affiches, et le Rétro à revoir depuis « Depuis mon arrivée ».

## Conséquences

- Le compte rendu par `/api/auth/me`, le login et MediaHub porte `created_at` et `profile_locked` :
  MediaHub reçoit deux champs de plus (`contract/mediahub/`), qu'il peut ignorer.
- Un autre serveur lié garde l'ancien nom d'un compte renommé dans `account_links.remote_username`
  jusqu'à ce que le lien soit refait : c'est un libellé, le lien tient à `remote_user_id`.
- Les autres appareils apprennent le nouveau nom et le verrou au prochain `/api/auth/me` du compte.
- Reste à faire : voir les deux pages tourner sur un téléviseur.
