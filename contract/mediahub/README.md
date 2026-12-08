# Contrat Onyx ↔ MediaHub (API d'intégration v1)

Les messages qu'Onyx et MediaHub s'échangent (ADR-0089). Ces fichiers sont une copie des exemples
de MediaHub (`docs/player-integration/v1/examples/` dans son dépôt), relue par
`server/handlers/mediahub_contract_test.go` : ce que MediaHub écrit doit se lire sans rien perdre,
et ce qu'Onyx envoie doit valoir le fichier. Un format qui change se change des deux côtés.

Base : `{MediaHub}/api/integrations/player/v1`.

| Fichier | Qui l'écrit → qui le lit | Route |
|---|---|---|
| `ping.json` | MediaHub → Onyx | `GET /ping` (test de liaison, dialecte, droits du compte) |
| `availability.json` | MediaHub → Onyx | `GET /availability/:tmdbId?type=`. Pour une série, `episodeOrder` dit le découpage des saisons que MediaHub a choisi : `{"groupId": "", "name": null, "seasons": []}` pour l'ordre de diffusion TMDB, `null` pour un film. Absent chez un MediaHub plus ancien : Onyx garde alors l'ordre qu'il connaît |
| `availability_episode_order.json` | MediaHub → Onyx | la même route pour une série découpée par un groupe d'épisodes TMDB (Blue Box, groupe « Seasons », 25 + 12). `seasons[]` y est numérotée dans ce groupe. Onyx retient `groupId` à chaque lecture (ADR 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub) |
| `availability_not_sent.json` | MediaHub → Onyx | la même route pour un titre demandé que le gestionnaire ne suit pas : `pending`, sa raison, et `requestState` (titre et saisons). Absent d'un MediaHub plus ancien |
| `requests_list_not_sent.json` | MediaHub → Onyx | `GET /requests` pour la même demande : `waiting` dit la même raison que la fiche |
| `availability_batch_request.json` | Onyx → MediaHub | `POST /availability` |
| `availability_batch.json` | MediaHub → Onyx | réponse de la précédente |
| `request_create.json` | app Onyx → MediaHub (relayé par Onyx) | `POST /requests`, série dans l'ordre de diffusion ou film : le corps part tel que l'app l'a écrit |
| `request_create_episode_group.json` | app Onyx → MediaHub (relayé par Onyx) | la même route pour une série qui suit un groupe d'épisodes : Onyx ajoute `episodeGroupId`, l'ordre dans lequel la fiche a numéroté les `seasons` |
| `request_create_response.json` | MediaHub → app Onyx (relayé) | réponse de la précédente |
| `requests_list.json` | MediaHub → Onyx | `GET /requests?scope=mine\|all` |
| `requests_list_downloading.json` | MediaHub → Onyx | la même route pendant un téléchargement suivi par sorraa : `progress` et `transfer` (l'étape en cours du titre, son état, son avancement) |
| `requests_list_arrived.json` | MediaHub → Onyx | la même route pour une demande passée disponible depuis moins de dix heures (sorraa) : `arrived` porte le nombre de releases arrivées, l'heure de la dernière et le temps mis (`recap`, en secondes). Onyx le garde sur le lot quand tout le lot est disponible |
| `request_detail.json` | MediaHub → Onyx | `GET /requests/:id`, réponse de `PATCH /requests/:id` |
| `request_moderate.json` | Onyx → MediaHub | `PATCH /requests/:id` |
| `request_feed.json` | MediaHub → Onyx | `GET /requests/feed?after=` |
| `progress.json` | MediaHub → Onyx | `GET /progress/:tmdbId?type=` : une entrée par release en route (`transfers`, sur le parcours demandé, téléchargement, import, disponible) et le résumé d'avant (`download`, `imports`). `finished` garde dix heures ce qui est arrivé, avec le temps mis à chaque étape (`recap`, en secondes). Onyx le rend tel quel à son app |
| (pas de corps) | Onyx → MediaHub | `POST /transfers/:id/import` : relance l'import d'une release dont l'import a échoué (`can.retryImport` du ping). `{ "success": true }`, `409` quand il n'y a rien à relancer |
| `releases.json` | MediaHub → Onyx | `GET /releases?tmdbId=&type=&season=&episode=` quand sorraa cherche (recherche interactive, ADR-0098) : jeton, verdict, aucune adresse. `season` et `episode` sont ceux que la fiche affiche, dans le découpage d'`episodeOrder` ; une saison qui n'est qu'une partie d'une saison TMDB (Blue Box, saison 2) répond `409` |
| `releases_arr.json` | MediaHub → Onyx | la même route quand Radarr/Sonarr cherchent : guid et adresse de téléchargement, pas de verdict |
| `release_grab.json` | app Onyx → MediaHub (relayé par Onyx) | `POST /releases` avec sorraa : le jeton suffit |
| `release_grab_arr.json` | app Onyx → MediaHub (relayé par Onyx) | `POST /releases` avec Radarr/Sonarr : la release en entier |
| (pas de fichier) | Onyx → MediaHub | `POST /library/removals` `{tmdbId, mediaType, season?}` : le titre (ou la saison) quitte son gestionnaire, qui en efface les fichiers, et ses demandes partent. Toujours `{manager, managerRemoved, requestsRemoved}` : une réponse sans `manager` n'est pas lue comme un retrait. `424` quand le gestionnaire refuse (`manager_failed`) ou n'a pas répondu à temps (`manager_timeout` : il retire peut-être encore le titre) ; `502` chez un MediaHub plus ancien. Onyx n'efface alors rien (ADR-0128). Annoncée par `library-removals` et, pour le compte, par `can.deleteMedia` dans le ping |
| (pas de corps) | Onyx → MediaHub | `GET /library/removals`, quand le ping n'annonce pas `library-removals` : `405` dit que la route existe (MediaHub la sert sans l'avoir annoncée), `404` qu'elle manque et que rien ne pourra être supprimé. Ne retire jamais rien |
| (pas de fichier) | Onyx → MediaHub | `POST /library/removals/requests`, même corps et même réponse : seules les demandes partent, le gestionnaire garde le titre. Annoncée par `removal-keep-tracking` dans le ping ; un MediaHub plus ancien répond `404` |
| `event_*.json` | MediaHub → Onyx | `POST {Onyx}/api/integrations/mediahub/events`. `media.imported` peut porter `settled: true` (sorraa) : le fichier est en place, le moniteur le regarde tout de suite. Il peut aussi porter `episodeGroupId` (le groupe d'épisodes TMDB dans lequel sorraa numérote les fichiers, `""` pour l'ordre de diffusion) et `previousPaths` (les anciens chemins d'un renommage) : `event_media_renamed.json` |

En-têtes de chaque appel d'Onyx : `Authorization: Bearer <clé d'intégration>` et, au nom d'un
compte, `X-Player-Username` et `X-Player-Id` (l'id stable du compte Onyx, ADR-0090). `X-Player-Features: request-state` annonce
qu'Onyx lit `requestState` ; sans lui, MediaHub garde les statuts d'avant ce champ. Chaque évènement porte en plus
`X-MediaHub-Event`, `X-MediaHub-Delivery` et `X-MediaHub-Signature: sha256=<HMAC-SHA256 du corps>`.

Ce qu'Onyx rend à son app à partir de ces messages (les lots de demandes, le flux, les droits) est
épinglé à part, dans `contract/requests_*.json`, par `TestAPIContract`.

## Se connecter à MediaHub avec son compte Onyx (ADR-0090)

Ces fichiers-là sont écrits par Onyx et relus par
`server/handlers/mediahub_sso_test.go` (`TestMediaHubLoginContract`, régénérés avec
`ONYX_UPDATE_CONTRACT=1`). Les valeurs aléatoires (jeton, étape, code) y sont fixées. Le compte est
désigné par `user.id`, jamais réutilisé ; `username` ne change pas et sert de nom affiché.

| Fichier | Qui l'écrit → qui le lit | Route (chez Onyx) |
|---|---|---|
| `onyx_login.json` | Onyx → MediaHub | `POST /api/auth/login` `{username,password}` → `200` |
| `onyx_login_otp.json` | Onyx → MediaHub | même route, `401` quand un code est attendu (clé `otp`) ; suite par `POST /api/auth/otp/login` `{challenge,code}`, qui rend `onyx_login.json` |
| `onyx_me.json` | Onyx → MediaHub | `GET /api/auth/me` (Bearer session) → `200` |
| `onyx_sso_redeem_request.json` | MediaHub → Onyx | `POST /api/integrations/mediahub/sso/redeem` (Bearer clé d'intégration) |
| `onyx_sso_redeem.json` | Onyx → MediaHub | réponse `200` de la précédente |

## Ce que MediaHub lit chez Onyx avec la clé (ADR-0102)

Écrits par Onyx, relus par `server/handlers/mediahub_directory_test.go` (régénérés avec
`ONYX_UPDATE_CONTRACT=1`). Aucun compte n'appelle : `Authorization: Bearer <clé d'intégration>` seul.

| Fichier | Qui l'écrit → qui le lit | Route (chez Onyx) |
|---|---|---|
| `onyx_integration_users.json` | Onyx → MediaHub | `GET /api/integrations/mediahub/users` (import des comptes) |
| `onyx_integration_link.json` | Onyx → MediaHub | `GET` et `PUT /api/integrations/mediahub/link` `{mediahub_url?, mediahub_api_key?}` |
| `onyx_integration_holdings_request.json` | MediaHub → Onyx | `POST /api/integrations/mediahub/holdings` (relu par `mediahub_holdings_test.go`) |
| `onyx_integration_holdings.json` | Onyx → MediaHub | réponse `200` de la précédente : ce que la bibliothèque détient de chaque titre demandé, tout ou rien (`500` à la moindre ligne illisible, `503` pendant un parcours ou disque démonté) |

`GET /api/integrations/mediahub/movies` et `/shows` rendent la forme de `/api/movies` et
`/api/shows` (« Ma médiathèque »), avec la progression du compte d'`X-Player-Id`.
`GET /api/integrations/mediahub/counts` rend `{movies, shows, episodes}` (accueil).

Erreurs : toujours `{"error": "…"}`. Login : `401` sans clé `otp` = mauvais identifiants, `429` +
`Retry-After`. Étape OTP : `401` « Code incorrect » (on peut redemander), `410` (on recommence au mot
de passe). Rachat : `401` mauvaise clé, `400` corps illisible, `410` code inconnu, expiré, déjà
utilisé ou compte supprimé.

Le code naît dans l'app Onyx : `POST /api/integrations/mediahub/sso` (session) rend
`{"url":"{mediahub_url}/api/auth/onyx/sso?code=<64 hex>","expires_in":60}` (épinglé côté app par
`contract/mediahub_sso.json`). Le navigateur ouvre `url` ; MediaHub rachète le code, ouvre sa
session et redirige.
