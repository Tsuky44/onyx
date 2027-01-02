# Un profil par défaut, et plusieurs comptes d'un coup

- **Statut :** accepté
- **Date :** 2027-01-02
- **Portée :** `server/handlers/user_rights.go`, `server/config/account_defaults.go`, `server/account_routes.go`, `server/handlers/{invitations,access_requests}.go`, `app/lib/screens/settings/widgets/admin/{account_rights_pages,arrival_rights_editor,bulk_rights_editor,bulk_rights_draft,users_master_detail,phone_accounts}.dart`.
- **Complète** l'[ADR-0001](0001-user-permissions-and-invitations.md).

## Contexte

Un compte arrivait avec les droits du gabarit de qui l'invitait. Celui d'un administrateur est presque toujours vide : ses liens créaient des comptes sans aucun droit, à régler un par un ensuite. Une demande d'accès acceptée donnait, elle, « demander des médias », écrit en dur.

## Décision

1. **Un profil par défaut**, réglé par qui gère les comptes (`app_settings`, clé `arrival_permissions`). Sans réglage, c'est « demander des médias ».
2. **Une seule règle pour toutes les entrées** (`arrivalRights`) : le gabarit de l'inviteur s'il en a un, sinon le profil par défaut. Elle vaut pour un lien et pour une demande acceptée, que l'inviteur administre ou non.
3. **Jamais `manage_users` dans ce profil.** Il sert aussi aux liens de ceux qui n'administrent rien : le droit d'inviter deviendrait le droit de tout faire.
4. **Plusieurs comptes se changent par différence** (`PUT /api/account-rights`, `grant` et `revoke`). Un droit qu'on ne nomme pas reste ce qu'il est pour chacun. L'app dit sur chaque ligne combien de comptes vont changer.
5. **Tous ou aucun.** Un compte refusé annule le lot. Le dernier administrateur se compte après les écritures, dans la même transaction.
6. **Les règles des droits sont à un seul endroit** (`saveRights`), pour un compte comme pour plusieurs.
7. **Choisir les droits d'un arrivant a la même borne que les changer ensuite** (`changesBeyond`). Un administrateur sans `manage_settings` pouvait créer un lien qui le donnait, et s'en servir lui-même.

## Écarté

- **Plusieurs profils nommés** (« Famille », « Amis »). Un serveur familial a une poignée de comptes : un profil et la sélection multiple suffisent.
- **Remplacer tous les droits des comptes choisis.** Donner un droit à cinq comptes aurait effacé leurs différences. « Reprendre le profil par défaut » le fait quand on le demande.
- **Cocher son propre compte dans l'app.** « Tout sélectionner » puis retirer un droit aurait pu se retourner contre soi.

## Conséquences

- Un gabarit vide ne veut plus dire « aucun droit » : il suit le profil par défaut. Un inviteur sans gabarit fait donc entrer des comptes qui peuvent demander des médias. Pour n'accorder aucun droit, il faut vider le profil par défaut.
- Les comptes et les liens déjà créés ne changent pas.
- L'app lit la capacité `account_rights` ; sans elle, rien de tout cela n'est montré.
- Les groupes de notifications gardent leur propre groupe par défaut.
