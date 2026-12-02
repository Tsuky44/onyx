# Une demande jamais partie au téléchargement est en attente, pas « jamais demandée »

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-01 (« pourquoi le film Closer il est dans
  mes demandes et que si je vais dessus y'a rien comme si personne l'avait jamais demandé »).
  Côté MediaHub : `tsc`, `verify-requested.ts` et les vraies routes sur une base jetable avec un faux
  sorraa. Côté serveur : tests du paquet `mediahub`, `go vet` Linux, et les tests de `handlers` sur
  une copie rendue compilable sous Windows. Côté app : **ni `flutter analyze` ni `flutter test`
  n'ont tourné**, et rien n'a été vu contre le vrai MediaHub.
- **Date :** 2026-12-01
- **Portée :** `server/mediahub/types.go`, `availability.go`, `seerr_media.go`,
  `server/handlers/library_presence.go`, `tmdb_requests.go`, `mediahub_batch.go`, `contract/mediahub/`,
  `app/lib/models/media_request.dart`, `app/lib/screens/requests/request_detail_screen.dart`,
  `widgets/request_detail_actions.dart`, `widgets/request_season_panel.dart`. Dans MediaHub :
  `lib/integrations/requested-availability.ts` et `requested-titles.ts` (nouveaux), `player-v1.ts`, les
  routes `availability` et `requests/:id` de l'API v1, `lib/services/media-status.ts`.
- **Complète** l'[ADR-0084](0084-la-bibliotheque-fait-foi-sur-la-disponibilite.md) et
  l'[ADR-0089](0089-mediahub-compagnon-de-demandes.md).

## Contexte

La carte de « Mes demandes » lit les lignes `media_requests` de MediaHub. La fiche et les pastilles
des affiches ne lisaient que la disponibilité, c'est-à-dire le gestionnaire de téléchargement.
« Closer » a été demandé le 8 mai 2026 ; sorraa n'est devenu un gestionnaire de MediaHub que le
29 octobre, et rien ne lui a transmis les demandes d'avant. La ligne restait « approuvée », sorraa
répondait « absent », et la même demande s'affichait en cours d'un côté, jamais faite de l'autre.
La carte n'avait pas de raison non plus : MediaHub n'en donne une que si le gestionnaire en donne une.

## Décision

1. **MediaHub décide, dans l'API joueur.** Un titre inconnu du gestionnaire qui a une demande encore
   attendue (statut 1, 2 ou 3) est `pending`, avec sa raison. Pour une série, saison par saison :
   une saison demandée et pas suivie est `pending`, les autres restent demandables. Une demande
   refusée, ou servie puis disparue, laisse le titre demandable.
2. **Un champ additif, `requestState`,** dit d'où vient ce `pending` : `not_sent`, `unconfirmed` (le
   gestionnaire n'a pas répondu, on n'affirme pas que la demande n'est pas partie) ou
   `awaiting_approval`. La route en lot lit les demandes en une requête pour la page.
3. **La bibliothèque garde le dernier mot** (ADR-0084). Un `pending` qui ne vient que d'une demande ne
   pèse rien face à un fichier : sans cette règle, une vieille demande aurait fait perdre « Lire » à
   un titre que la bibliothèque détient.
4. **La fiche propose « Redemander »** à la place de « En cours de traitement » quand la demande est
   `not_sent` (champ `resendable` du serveur, titre et saison). « Demander » était le seul recours
   depuis Onyx pour envoyer une demande orpheline : le retirer sans rien mettre à la place l'aurait
   enfermée. MediaHub reprend la ligne existante au lieu d'en créer une.

## Écarté

- **Croiser les demandes et la disponibilité dans l'app ou le serveur Onyx.** Onyx ne connaît que les
  demandes du compte, et la règle aurait existé deux fois.
- **Corriger `getMediaAvailability` de MediaHub.** La synchronisation, les pages web de MediaHub et
  le cache de 60 s la partagent : la raison y aurait survécu à la suppression de la demande.
- **Deviner les saisons d'une ligne qui n'en porte pas** (import Jellyseerr) : elle ne vaut que pour
  le titre.

## Conséquences

- Un MediaHub plus ancien, OnyxHub, Overseerr et Jellyseerr ne rendent pas `requestState` : rien ne
  change avec eux. Seerr compte déjà les demandes dans le statut d'un titre.
- Un serveur Onyx plus ancien ignore le champ, et un titre de sa bibliothèque qui a une demande
  orpheline y aurait perdu « Lire ». Onyx annonce donc qu'il le lit (`X-Player-Features:
  request-state`), et MediaHub garde les statuts d'avant pour qui ne l'annonce pas : les deux se
  publient dans l'ordre qu'on veut.
- La fiche d'une série de la bibliothèque dit « déjà demandée » d'une saison jamais partie ; la
  redemander se fait depuis sa fiche de demande.
