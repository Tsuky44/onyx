# Le découpage des saisons d'une série est choisi par MediaHub, relu à chaque disponibilité

- **Statut :** accepté. Couvert par les tests du serveur ; **pas encore vérifié contre un vrai
  MediaHub**, qui publie `episodeOrder` en même temps que ce changement.
- **Date :** 2026-12-08
- **Portée :** `mediahub/types.go` (`Availability.EpisodeOrder`), `handlers/mediahub.go`
  (`fetchMediaHubAvailability`, `MediaHubRequest`), nouveau `handlers/mediahub_episode_order.go`,
  `handlers/show_seasons.go` (`mergeMissingSeasons`), `handlers/tmdb_requests.go` et nouveau
  `handlers/tmdb_request_seasons.go` (fiche de demande), `handlers/tmdb_season_order.go`,
  `episodeorder` (`SourceMediaHub`, `StoredGroup`). Contrat `contract/mediahub/availability.json`,
  `availability_episode_order.json`, `request_create_episode_group.json`. Complète l'ADR
  2026-12-07-tsuky-ordre-des-episodes-d-une-serie. Côté sorraa : son ADR 0070.

## Contexte

Pour les animés, Onyx et ses demandes affichaient les saisons de la diffusion TMDB. Blue Box
(TMDB 207347) y est une saison de 37 épisodes, alors que les plateformes en font deux, 25 + 12.
Demander « saison 1 » téléchargeait donc toute la série. Dans la bibliothèque, les fichiers
`S02E01` à `S02E12` que sorraa avait renommés restaient « Épisode N », sans fiche, et la saison 1
affichait 37 épisodes.

L'ADR du 2026-12-07 avait appris à Onyx à suivre un groupe d'épisodes TMDB. Mais il ne
l'apprenait que par un seul message : le webhook `media.imported` qui porte `episodeGroupId`. Si ce
message se perd (Onyx éteint, livraison abandonnée, import fait avant la mise à jour), plus rien
ne le rattrape, et la série reste pour toujours dans l'ordre de diffusion.

L'utilisateur a tranché : c'est **MediaHub**, là où l'on demande, qui choisit le découpage. Par
défaut, c'est celui des plateformes, le groupe TMDB « Seasons » quand il découpe plus finement que
TMDB. Sorraa numérote déjà ses demandes et ses fichiers dans cet ordre (son ADR 0070). Onyx s'y
adapte.

## Décision

1. **La disponibilité porte l'ordre.** `GET /availability/:tmdbId?type=tv` rend `episodeOrder`
   (`groupId`, `name`, `seasons[]`). Onyx le retient à **chaque** lecture
   (`fetchMediaHubAvailability` → `episodeorder.Set(…, SourceMediaHub)`), où que la disponibilité
   soit lue : fiche bibliothèque, fiche de demande, catalogue, carte de fin de saison. Quand
   l'ordre change, les épisodes déjà indexés se relisent chez TMDB
   (`indexer.RefreshShowEpisodeOrder`). C'est ce qui rend aux fichiers `S02Exx` de Blue Box leur
   titre, leur image et leur résumé.
   - `groupId: ""` : l'ordre de diffusion. La ligne de la série s'efface.
   - `null` : un film, rien à retenir.
   - **Champ absent** : un MediaHub plus ancien. Onyx garde ce qu'il sait déjà (un ordre annoncé par
     sorraa, par exemple).
2. **MediaHub d'abord, les saisons ensuite.** `FetchLibraryShowSeasons` lit la table, donc la
   fiche bibliothèque (`mergeMissingSeasons`) et la fiche de demande (`TmdbRequestDetails`)
   consultent MediaHub **avant** de construire leurs saisons. Une série pas encore dans la
   bibliothèque s'affiche ainsi dans le découpage choisi dès la première ouverture. Sur la fiche de
   demande, les saisons, leurs épisodes (`requestEpisodesInGroup`) et l'épisode suivant ou
   précédent sont numérotés dans le groupe : l'épisode 30 de la diffusion s'annonce S02E05.
3. **Les statuts par saison** (`mediaHubSeasonStatuses`, `seasons[]` de la disponibilité) sont
   numérotés par MediaHub dans ce même ordre. Ils tombent donc sur les numéros affichés sans aucune
   conversion.
4. **Une demande dit l'ordre qu'elle suit.** L'app envoie les numéros de saison qu'elle a affichés,
   sans rien calculer. En relayant `POST /requests` d'une série, Onyx ajoute `episodeGroupId`, le
   groupe enregistré pour cette série (`withEpisodeGroup`). Il n'ajoute rien pour l'ordre de
   diffusion, ni pour un film, ni quand le corps porte déjà le champ. Ce corps-là part alors tel
   que l'app l'a écrit.
5. **Le dernier qui parle a raison.** Le webhook de sorraa (`SourceManager`) et la disponibilité de
   MediaHub (`SourceMediaHub`) écrivent la même ligne. Les deux disent le même groupe, puisque
   sorraa suit celui de MediaHub. En cas de désaccord passager, la prochaine disponibilité remet
   l'ordre de MediaHub.

## Ce que cela change dans l'ADR du 2026-12-07

- Son point 4, « le gestionnaire fait foi », devient : **MediaHub fait foi**. Le webhook
  `media.imported` n'est plus la seule source de l'ordre. Il reste lu, mais la disponibilité
  rattrape un message perdu.
- Sa conséquence « Onyx garde l'ordre de diffusion tant que MediaHub ne relaie pas
  `episodeGroupId` » ne vaut plus que pour un MediaHub d'avant `episodeOrder`.
- Sa limite « les statuts de demande par saison restent numérotés comme la diffusion » est levée
  avec un MediaHub qui publie `episodeOrder`. Avec un MediaHub plus ancien, elle reste.
- La numérotation d'un groupe ne change pas : la saison est l'`order` du groupe, l'épisode son
  `order + 1`. MediaHub, sorraa et Onyx comptent pareil.

## Conséquences

- La relecture coûte une requête SQLite par disponibilité de série (aucune écriture si l'ordre n'a
  pas changé). Le cache de 30 s des statuts par saison couvre la fiche bibliothèque.
- Une série vue seulement dans le catalogue peut avoir une ligne dans `show_episode_orders` sans
  être dans la bibliothèque. C'est voulu : sa fiche de demande en a besoin.
- Onyx ne lit pas `episodeOrder.seasons[]`. Il recompte les saisons du groupe chez TMDB (paquet
  `episodeorder`, en cache 12 h), avec la même règle. Le champ est décodé pour que le contrat se
  lise sans rien perdre.
- Avec Overseerr ou Jellyseerr, rien ne change : leur disponibilité ne porte pas `episodeOrder`.
- Pas encore traité : le choix manuel de l'ordre dans « Corriger la fiche » ; la recherche
  interactive d'une release (`GET /releases?season=&episode=`), qui envoie les numéros affichés
  sans `episodeGroupId`.

## Alternatives écartées

- **Garder le webhook comme seule source** : un message perdu suffit à figer une série dans le
  mauvais découpage, sans moyen de le rattraper.
- **Faire choisir l'ordre par Onyx** : c'est MediaHub qui envoie la demande au gestionnaire. Deux
  choix indépendants finiraient par diverger.
- **Lire les saisons dans `episodeOrder.seasons[]` plutôt que chez TMDB** : Onyx a besoin de la
  correspondance épisode par épisode (titre, image, résumé de S02E05 = S01E30), que seul le groupe
  TMDB donne.
- **Toujours envoyer `episodeGroupId`, `""` compris** : rien ne dit qu'un MediaHub accepte une
  chaîne vide dans une demande. Sans le champ, il numérote déjà dans l'ordre qu'il a lui-même
  annoncé.
