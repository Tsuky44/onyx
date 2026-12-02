# Une dépendance en panne répond 424, jamais 502 ni 504

- **Statut :** accepté.
- **Date :** 2026-12-01
- **Auteur :** fytroz
- **Portée :** `server/handlers/json_errors.go` (`statusDependencyFailed`), `server/handlers/mediahub.go`
  (`relayedStatus`), `server/handlers/admin_storage_failure.go`, les réponses `502` de `emby_sync.go`,
  `federation_routes.go`, `tmdb_discover.go` et `tmdb_requests.go`,
  `server/codeguard/gateway_status_test.go`, `app/lib/screens/settings/storage/storage_texts.dart`.
- **Contredit** l'[ADR-0077](0077-notification-des-nouvelles-demandes.md) et l'[ADR-0115](0115-le-stockage-se-gere-aussi-depuis-l-administration.md)
  sur le code d'un compagnon en panne (`502`).

## Contexte

Une suppression refusée s'affichait « La suppression a échoué. », sans raison. Le serveur en donnait
pourtant une, en JSON, avec un `502`. Or Cloudflare, devant le serveur, met sa propre page à la place de
tout `502` ou `504` venu de l'origine ; la laisser passer (« Origin Error Pages ») est réservé à son offre
Enterprise. nginx fait de même dès qu'une page d'erreur lui est donnée. Aucune explication portée par un
`502` ne pouvait donc arriver à l'app.

## Décision

- **Un échec dont la cause est un service qu'Onyx appelle répond `424`** (« Failed Dependency », RFC 4918),
  avec son `{error}`. Ni `502`, `503` ou `504` (les codes des proxys), ni `401` (une session expirée pour
  l'app), ni `404` (un serveur trop ancien). `500` passerait Cloudflare, mais dirait une panne d'Onyx.
- **Ce que MediaHub répond garde son code et son corps**, sauf ses `5xx` et son `401`, qui deviennent `424`.
  Son `501` reste : l'app y lit « ce compagnon ne sait pas faire ».
- **`503` reste le code de « aucun compagnon réglé »** : l'app n'en lit que le code, et une app plus ancienne
  aussi. Le `503` de MediaHub lui-même ne se confond plus avec lui.
- **Une réponse sans `{error}` (une phrase) n'est pas du serveur**, ni celle d'un code qu'il n'écrit jamais
  (`408`, `504`, `520` et plus), même en JSON. De MediaHub, une panne sans `code` est celle d'un proxy. L'app dit son code et ce qu'on peut en comprendre :
  `521`, `523`, `525`, `526` et `530` disent que le proxy n'a pas joint le serveur, tout autre `5xx` que la
  demande a pu arriver, un `4xx` qu'elle ne l'a pas pu.
- `codeguard/gateway_status_test.go` refuse un `502` ou un `504` écrit par un handler. Seule exception, le
  téléchargement d'un installeur, dont personne ne lit le corps.

## Conséquences

- Une app plus ancienne affiche le message tel quel : elle lit `{error}` quel que soit le code, et ne
  distingue que `404`, `401`, `501` et `503`.
- Un serveur plus ancien répond encore `502` à tout refus. Derrière Cloudflare, l'app dit que l'explication
  s'est perdue ; sans proxy, elle la montre. Dans les deux cas elle ne sait pas si le titre est parti, et une
  suppression groupée s'arrête là.
- Une règle de page d'erreur posée à la main chez Cloudflare (« Custom Error Rules », offres payantes) peut
  remplacer n'importe quel code, `424` compris.
- MediaHub a le même défaut sur `POST /library/removals` (`502`) et sur son propre gestionnaire de stockage :
  le premier a son correctif sur une branche de MediaHub (`424`), le second reste à faire.
