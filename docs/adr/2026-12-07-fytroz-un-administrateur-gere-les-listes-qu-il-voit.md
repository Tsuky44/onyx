# Un administrateur gère les listes qu'il voit

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-07 (« vu que je suis admin, que je
  puisse modifier les listes sur mon serveur créées par n'importe qui » ; « que les listes des
  autres utilisateurs apparaissent un peu plus gros dans la page liste »).
- **Date :** 2026-12-07
- **Portée :** le serveur (`server/watchlists/watchlists.go`, `server/watchlists/members.go`,
  `server/watchlists/read.go`, `server/models/watch_list.go`, `contract/watch_list.json`,
  `contract/watch_lists.json`) et l'app (`app/lib/models/watch_list.dart`,
  `app/lib/screens/lists/list_detail_screen.dart`,
  `app/lib/screens/lists/widgets/list_detail_actions.dart`,
  `app/lib/screens/lists/widgets/watch_list_cards.dart`,
  `app/lib/screens/lists/lists_overview_wide.dart`,
  `app/lib/widgets/global/watch_list_members_sheet.dart`).
  Contredit l'ADR-0129 sur un point : « gérer la liste (renommer, partager, inviter, supprimer)
  reste au seul propriétaire ». Contredit l'ADR-0159 sur un point : « listes partagées au second
  plan » ne veut plus dire « plus petites ».

## Contexte

Une liste partagée avec tout le serveur ne se modifiait que par son propriétaire et ses invités
(ADR-0070, ADR-0127, ADR-0129). Celui qui tient le serveur n'avait aucun moyen de corriger,
ranger ou retirer ce qu'un compte y publie pour tous, sinon en ouvrant la base.

Dans la vue large, les listes des autres tenaient dans des cartes de 96 px à mini-affiches de
40 px : lisibles, mais trop petites pour qu'on reconnaisse les affiches.

## Décision

1. **Qui administre les comptes gère les listes.** Le propriétaire du serveur (`is_owner`) et
   tout compte qui tient le droit `manage_users` gèrent comme leur propriétaire les listes des
   autres : titres, catégories, ordre, nom, description, partage, invités, suppression. Le
   droit est précis, comme partout ailleurs (`Permissions.IsAdmin` n'est qu'un raccourci
   d'affichage) : gérer les comptes, c'est aussi gérer ce qu'ils publient pour tout le serveur.
2. **Seulement ce qu'il voit.** La règle ne change pas qui lit une liste. Une liste privée où
   l'administrateur n'est pas invité répond toujours `404`, pour lui comme pour un autre, et
   n'apparaît pas dans sa page. `listAccess.manages()` s'écrit
   `propriétaire ou (administrateur et visible)` et tient la règle en un seul endroit du
   package `watchlists`.
3. **Ce qui reste au propriétaire.** Il n'est pas l'invité de sa propre liste, même quand un
   administrateur invite pour lui (`ErrInvalid`). « À regarder plus tard » d'un autre ne se
   supprime ni ne se renomme davantage.
4. **Une liste rendue privée quitte l'administrateur.** S'il retire le partage de la liste d'un
   autre sans y être invité, elle n'existe plus pour lui : la réponse du `PUT` la rend avec
   `can_manage: false`, et l'app ferme la page en le disant.
5. **`can_manage` dans le résumé d'une liste.** Le serveur dit qui gère ; `can_edit` est vrai
   pour qui gère. Le champ est additif : pas de capacité sur `/api/ping` (ADR-0051, comme
   l'ADR-0159). Un serveur plus ancien ne l'envoie pas et l'app retombe sur `is_mine`.
6. **Dans l'app,** le menu « ⋯ », le bouton « Partager » et la feuille des invités suivent
   `canManage` au lieu de `isMine`. La suppression de la liste d'un autre nomme son
   propriétaire avant de confirmer. La feuille des invités ne propose pas le propriétaire, et le
   choix « Privée » y dit « {propriétaire} et les personnes invitées » au lieu de « Vous ».
7. **Écrire partout n'est pas ranger partout.** La feuille « Ajouter à une liste »,
   « Déplacer vers… » et la légende « vous pouvez l'enrichir » ne retiennent que les listes où
   le compte est invité à remplir (`WatchList.isGuestEditor`) : sans cela, un administrateur y
   verrait toutes les listes partagées du serveur.
8. **Les cartes des autres grandissent.** Dans la vue large, une carte de « Partagées par les
   autres » montre des affiches de 52 px (40 avant), un nom en `callout`, et sa hauteur se
   calcule (`SharedWatchListCard.heightFor`) au lieu d'un 96 px mis à l'échelle du texte. Elle
   reste au second plan par son fond, plus par sa taille. Le téléphone, la tablette étroite et
   la télévision montraient déjà les listes des autres à la taille des siennes.

## Alternatives écartées

- **L'administrateur voit aussi les listes privées.** Ce serait lui donner à lire ce qu'un
  compte a choisi de ne montrer à personne, et remplir sa page d'un « À regarder plus tard »
  par compte. La demande parle de modifier, pas de lire davantage.
- **Exiger tous les droits (`IsAdmin`).** Aucune garde du serveur ne le fait ; un compte à qui
  l'on retire un droit sans rapport (supprimer des médias) perdrait la main sur les listes.
- **Un droit `manage_lists` de plus.** Une colonne, une migration et une case dans les
  invitations pour un geste rare ; `manage_users` désigne déjà ceux qui répondent des comptes.
- **Interdire à l'administrateur de retirer le partage.** C'est le geste de modération le plus
  doux (cacher sans supprimer) ; on l'accepte, et la page se ferme.

## Conséquences

- Un compte qui tient `manage_users` sans être propriétaire du serveur gère lui aussi les
  listes partagées : c'est voulu, et se retire avec le droit.
- Le serveur ne retient pas qui a modifié une liste : une modification faite par un
  administrateur ne se distingue pas de celle du propriétaire.
- Les tests : `server/watchlists/moderation_test.go`, et côté app `test/watch_lists_test.dart`,
  `test/list_detail_test.dart`, `test/lists_overview_wide_test.dart`.
