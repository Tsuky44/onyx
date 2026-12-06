# « Mes demandes » se relit sur place, et la fiche d'une demande dit ce qui est vu

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-06 (« quand on supprime ça remonte tout
  en haut », « qu'on puisse après avoir demandé revoir ce qu'on a demandé », « un petit truc qui
  affiche les épisodes vus »). Vérifié par les tests du serveur et de l'app ; **pas encore vu sur un
  appareil ni contre un vrai MediaHub**.
- **Date :** 2026-12-06
- **Portée :** `app/lib/screens/requests/my_requests_screen.dart`, `requests_screen.dart`,
  `widgets/request_season_list.dart`, `widgets/request_season_panel.dart`,
  `app/lib/providers/media_requests_provider.dart`, `app/lib/widgets/global/live_refresh.dart`,
  `app/lib/models/media_request.dart`, `app/lib/models/my_request.dart`,
  `server/mediahub/types.go`, `server/mediahub/requests.go`, `server/handlers/mediahub_link.go`,
  `contract/requests_access.json`, `server/handlers/request_watch.go` (nouveau),
  `server/handlers/tmdb_requests.go` (`GET /api/requests/media/:id` et
  `/api/requests/media/:id/seasons/:num/episodes`).
- **Complète** l'[ADR du 2026-11-30](2026-11-30-fytroz-l-onglet-demandes-a-deux-vues-et-suit-ses-demandes.md)
  et l'[ADR du 2026-12-01](2026-12-01-fytroz-chacun-retire-ses-demandes.md).

## Contexte

Trois gênes sur l'onglet Demandes.

1. **Supprimer une demande ramenait la liste à son début.** Après une décision, `_reload`
   remplaçait la liste par l'écran d'attente le temps de la relire : la liste était détruite puis
   reconstruite, à zéro. Sur un bureau, où la liste est longue et où l'on supprime à la suite, il
   fallait redescendre à chaque fois.
2. **Une demande faite ailleurs dans l'app ne se retrouvait pas dans « Mes demandes ».** L'onglet
   reste monté sous les autres (`ShellTabStack`). Laissé sur « Mes demandes », il gardait la liste
   lue à son ouverture : une demande partie d'une fiche ouverte par la recherche n'y entrait pas, et
   une liste vide n'avait ni relecture périodique ni geste pour la relire sur un bureau.
3. **La fiche d'une demande ne disait rien de ce qu'on avait vu.** Elle dessine les saisons et les
   épisodes de TMDB, pas ceux de la bibliothèque : pour une série qu'on suit au fil des demandes,
   rien ne disait où on en était.

## Décision

1. **Une relecture sur place** (`_reloadInPlace`) après une décision, un retrait ou une demande
   envoyée : la liste montrée reste à l'écran jusqu'à la réponse, qui la remplace sans passer par
   l'attente ni rejouer la cascade. La liste garde donc sa place. Un échec retombe sur `_reload`,
   qui dit l'erreur. Changer de périmètre (« Les miennes » / « Tous les comptes ») garde le
   rechargement complet : c'est une autre liste.
2. **Le provider compte ce qui part** (`MediaRequestsProvider.sent`, incrémenté par `request` et
   `grabRelease`). `RequestsScreen` le passe à `MyRequestsScreen.sent`, qui se relit sur place quand
   il change. Envoyer une release relit aussi le bandeau, comme une demande.
3. **`LiveRefresh.onReturn`** : le retour sur l'écran relit même quand rien n'est en route, et la
   liste vide est désormais sous `LiveRefresh` comme la liste pleine. Une demande faite depuis un
   autre appareil apparaît au retour sur l'onglet.
4. **Le serveur dit « vu », l'app l'affiche.** `watchedRequestEpisodes` retrouve les épisodes que le
   compte a finis par le numéro TMDB de la série, puis par numéro de saison et d'épisode, les seuls
   repères communs à TMDB et à la bibliothèque. Deux champs additifs : `watchedEpisodes` sur chaque
   saison de `GET /api/requests/media/:id`, `watched` sur chaque épisode de
   `.../seasons/:num/episodes`. Même règle que la fiche de la série (`loadSeasonWatchStats`) : un
   épisode sans fichier ne compte pas.
5. **Dans la fiche**, le tour de la bulle d'une saison se remplit de ce qui est vu
   (`SeasonBubbleEntry.watched`, le dessin de la fiche d'une série), l'en-tête de la saison ouverte
   le compte (« 12/38 épisodes vus ») et chaque épisode fini porte la pastille `WatchBadge` des
   affiches, ou une coche près de son numéro quand il n'a pas de capture.

## Écarté

- **Retirer la carte tout de suite, avant la réponse du compagnon.** La carte porte déjà son état
  d'envoi (`busy`), et un refus du compagnon (Overseerr ne laisse retirer que ce qui attend une
  décision) aurait fait réapparaître une carte disparue.
- **Qu'Onyx tienne son propre registre de ce que chaque compte a demandé.** Voir « Limites » : la
  cause est chez MediaHub, corrigée chez lui, et la règle aurait existé deux fois (ADR-0089).

## Limites

Une demande manquait dans « Les miennes » pour des raisons qui tenaient à MediaHub, lues dans son
code le 2026-12-06. Trois sont corrigées chez lui le même jour, sur la branche `fytroz-mes-demandes`
de `Tsuky44/mediahub` (partie de `FyTrOz`, **à relire et fusionner** : tant qu'elle ne tourne pas,
rien ne change) :

- un film déjà demandé par un autre compte : la ligne était reprise et gardait son premier
  demandeur. Chaque demandeur a désormais sa ligne (`lib/services/request-owner.ts`) ;
- une saison déjà demandée par un autre compte : aucune ligne n'était créée pour le second. Même
  règle ;
- un compte Onyx sans compte MediaHub : ses lignes n'ont pas de `userId`, et `scope=mine` rendait
  une liste vide. MediaHub les retrouve par le nom présenté (`X-Player-Username`) et l'annonce par
  la fonction `my-requests-by-name` de son ping.

Onyx lit cette fonction (`mediahub.Ping.RequestsByName`, `requestsByName` dans
`GET /api/requests/access`) : l'avertissement « vos demandes partent, mais ne se retrouvent pas
ici » et la réserve du test du lien ne s'affichent plus que devant un MediaHub qui ne l'annonce pas.

Reste, **non corrigé** : une release envoyée par la recherche interactive (`POST /releases`) ne
crée aucune ligne de demande. Lui en donner une n'est pas sans risque : le rapprochement périodique
de MediaHub renvoie au gestionnaire toute demande dont il ne connaît pas le titre, et une ligne née
d'un seul épisode pris à la main pourrait relancer le téléchargement de la saison entière.

## Conséquences

- Un serveur plus ancien ne rend ni `watched` ni `watchedEpisodes` : la fiche ne montre rien de vu,
  sans erreur. Une app plus ancienne ignore les deux champs.
- Les deux routes de la fiche lisent désormais le compte qui appelle : leur réponse n'est plus la
  même pour tous, et ne doit pas être mise en cache par titre seul.
- Tests : `server/handlers/request_watch_test.go`, `app/test/request_watched_episodes_test.dart`,
  « supprimer une demande garde la liste à sa place » et « une demande partie ailleurs dans l'app
  relit la liste » dans `app/test/my_requests_test.dart`, `onReturn` dans
  `app/test/live_refresh_test.dart`, « un compte sans homonyme n'est prévenu que si MediaHub ne lui
  rend pas ses demandes » dans `app/test/my_requests_test.dart`,
  `TestAnUnknownNameFindsItsRequestsOnlyWhereMediaHubSaysSo` côté serveur.
