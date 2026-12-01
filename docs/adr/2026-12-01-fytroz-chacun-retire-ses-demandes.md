# Chacun retire ses propres demandes

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-01 (« faut qu'on puisse chacun supprimer
  ses demandes »). Vérifié par les tests du serveur et de l'app ; **pas encore essayé contre un vrai
  MediaHub, Overseerr ou Jellyseerr**.
- **Date :** 2026-12-01
- **Portée :** `server/handlers/mediahub_withdraw.go` (nouveau), `server/main.go`,
  `server/handlers/ping.go` (capacité `request_withdraw`), `server/i18n/en.go`, `contract/ping.json`,
  `app/lib/services/api/my_requests.dart` (`withdrawRequests`, `supportsRequestWithdraw`),
  `app/lib/models/server_capabilities.dart`, `app/lib/screens/requests/my_requests_screen.dart`.
- **Complète** l'[ADR-0089](0089-mediahub-compagnon-de-demandes.md) : la modération reste réservée à
  `manage_settings`.

## Contexte

Supprimer une demande passait par `POST /api/requests/moderation`, que le serveur réserve à
`manage_settings`. Une demande faite par erreur, ou devenue inutile, restait donc en place jusqu'à
ce qu'un administrateur la retire.

## Décision

1. **Une route à part, `POST /api/requests/mine/withdraw`** (`{"requestIds": [...]}`), au droit
   `request_media`, celui de demander. Elle ne supprime que : pas d'approbation, pas de refus.
2. **Onyx vérifie la propriété** avant d'agir : il relit les demandes du compte chez le compagnon
   (portée `mine`) et refuse en 403 (« Cette demande n'est pas la vôtre ») tout lot qui contient une
   ligne absente, sans rien supprimer.
3. **Le compagnon garde le dernier mot.** La suppression part au nom du compte de même nom ; si son
   rôle ne la permet pas (Overseerr et Jellyseerr ne laissent retirer que ce qui attend encore une
   décision), son refus remonte tel quel à l'app, qui l'affiche.
4. **Dans l'app**, « Les miennes » de « Mes demandes » montre « Supprimer » sur chaque demande, après
   confirmation, dès que le serveur annonce `request_withdraw` et que la demande a des lignes chez le
   compagnon (pas avec OnyxHub). Un lot de série part en entier, comme pour la modération.

## Conséquences

- Un compte sans homonyme chez Overseerr ou Jellyseerr agit par le compte de la clé (ADR-0136) : ses
  « demandes » sont celles de ce compte partagé, et il peut donc retirer celles des autres comptes
  sans homonyme. C'est déjà ce qu'il voit dans « Les miennes ».
- Ce que Radarr, Sonarr ou sorraa ont déjà téléchargé reste en place : la confirmation le dit.
- Tests : `server/handlers/mediahub_withdraw_test.go`, groupe « chacun supprime ses propres
  demandes » de `app/test/my_requests_test.dart`.
