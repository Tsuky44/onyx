# ADR 2026-12-01 (fytroz) : ce qu'Onyx détient, tout ou rien

- **Statut :** accepté
- **Date :** 2026-12-01
- **Portée :** `server/handlers/mediahub_holdings.go`, `POST /api/integrations/mediahub/holdings`,
  `contract/mediahub/onyx_integration_holdings*.json`. Prolonge l'ADR-0102. Le rapprochement lui-même
  vit dans MediaHub (`lib/services/request-reconcile.ts`, `docs/sorraa-integration.md`).

## Contexte

MediaHub garde des demandes dont le film a été supprimé, et d'autres que le gestionnaire actuel n'a
jamais reçues (faites du temps de Radarr). Il les rapproche de sorraa : une demande arrivée dont le
titre n'est plus là disparaît, une demande jamais arrivée est renvoyée. Or sorraa ne sait rien de ce
que Radarr a posé : le titre s'y dit `absent` et se lit très bien dans Onyx. Onyx doit donc pouvoir
dire « je ne l'ai pas », et c'est une suppression automatique qui en dépend.

`/movies` et `/shows` ne le peuvent pas. Une ligne illisible y est sautée, `rows.Err()` n'y est pas
relu, et une statistique en échec rend `available_episode_count: 0` pour toutes les séries : de quoi
afficher un écran, pas de quoi affirmer une absence. `/shows` ne dit rien des saisons.

## Décision

- **Une route dédiée, qui répond en entier ou échoue.** `500` à la première ligne illisible. Les
  routes existantes ne changent pas : les durcir casserait « Ma médiathèque » pour une ligne abîmée.
- **Le silence quand le catalogue ne peut rien affirmer** : `503` pendant un parcours, sans
  bibliothèque, ou si le dossier d'une bibliothèque est absent ou vide. Un disque démonté ressemble
  à un disque vidé.
- **Le catalogue fait foi, pas le disque.** Un fichier effacé à la main reste « détenu » jusqu'au
  parcours qui le retire, avec les garde-fous de l'indexeur. L'erreur va dans le bon sens.
- **Les titres non identifiés sont rendus par leur nom.** Un fichier que TMDB n'a pas reconnu n'a
  pas d'identifiant : répondre « 0 fichier » serait vrai et trompeur. MediaHub compare les noms et
  s'abstient au moindre rapprochement.
- **Les totaux sont rendus**, pour qu'une bibliothèque vide se voie.
- **La clé suffit**, comme pour les autres lectures de l'ADR-0102. Pas de capacité sur `/api/ping` :
  seul MediaHub appelle, et un `404` vaut pour lui « on ne sait pas », donc rien ne se fait.

## Conséquences

- Une bibliothèque déclarée sur un dossier durablement absent rend la route muette : MediaHub ne
  supprime plus rien tant qu'elle n'est pas remontée ou retirée. C'est voulu.
- Une saison rangée sans numéro compte pour la saison 0. MediaHub tient la série pour « incertaine »
  dans ce cas et n'y touche pas.
- Deux noms très différents d'un même film non identifié (titre original, titre français) ne se
  rapprochent pas : c'est le reste de risque, borné par la preuve d'arrivée, la confirmation dans la
  durée et le plafond côté MediaHub.
