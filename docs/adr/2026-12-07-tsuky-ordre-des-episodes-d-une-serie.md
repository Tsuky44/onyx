# Une série suit l'ordre d'épisodes que son gestionnaire annonce, et un épisode détenu est sorti

- **Statut :** accepté. Couvert par les tests du serveur ; **pas encore regardé tourner sur un
  serveur déployé**, et MediaHub ne relaie pas encore `episodeGroupId` ni les renommages.
  Complétée par l'ADR 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub : MediaHub
  choisit le découpage, et Onyx le relit à chaque disponibilité, plus seulement au webhook.
- **Date :** 2026-12-07
- **Portée :** nouveau paquet `server/episodeorder`, migration 40 (`show_episode_orders`).
  `indexer/episode_metadata.go` (`fetchTMDBEpisode`), `indexer/translations.go`,
  `indexer/episode_order_refresh.go`. `mediahub/events.go` (`ImportedData`),
  `handlers/mediahub_events.go`. `handlers/tmdb_season_order.go` (fiche série, épisode suivant),
  `handlers/calendar.go`, `handlers/calendar_order.go`, `calendar/calendar.go`. Contrat
  `contract/mediahub/event_media_renamed.json`. Côté sorraa : son ADR 0038.

## Contexte

Les animés n'ont pas le même découpage sur TMDB et sur les plateformes. Blue Box (TMDB 207347)
est une seule saison de 37 épisodes dans l'ordre de diffusion de TMDB. Netflix et les releases
en font deux saisons, 25 + 12. TMDB connaît ce découpage par ses **groupes d'épisodes** (le
groupe « Seasons », type Production), mais Onyx ne les lisait pas.

Sorraa, lui, choisissait déjà un groupe d'après les releases qu'il reconnaît, mais seulement pour
les lire : il rangeait les fichiers en `Season 01/…S01E30`. Depuis son ADR 0038, il les nomme
dans l'ordre choisi (`Season 02/…S02E05`) et annonce cet ordre (`media.episodeGroupId`) dans
ses webhooks. Il envoie aussi un évènement `renamed` par fichier déplacé. Onyx doit lire ces
fichiers.

Deuxième problème, rapporté en même temps : TMDB datait l'épisode 11 d'Overgeared du vendredi
11 décembre, alors que sorraa l'avait importé (VF Crunchyroll) le 6. Le calendrier d'Onyx
l'annonçait « vendredi », comme prochain épisode.

## Décision

1. **TMDB reste l'identité.** On ne prend pas d'autre fournisseur. Une série peut suivre un
   groupe d'épisodes TMDB, enregistré par identifiant TMDB de la série dans
   `show_episode_orders` (`group_id`, `source`). Sans ligne, c'est l'ordre de diffusion.
2. **La bibliothèque garde les numéros des fichiers.** Le paquet `episodeorder` traduit
   seulement à la frontière avec TMDB, qui ne connaît que la diffusion. `Mapping.Aired`
   (fichier → diffusion) sert à l'indexation, au rattrapage, aux traductions et aux saisons de la
   fiche. `Mapping.InGroup` (diffusion → groupe) sert à l'affichage du calendrier. La
   numérotation d'un groupe suit **exactement la règle de sorraa** : la saison est `order` du
   groupe, l'épisode est `order + 1`. Sinon, le même fichier désignerait deux épisodes.
3. **Un numéro que le groupe ne liste pas est déjà celui de la diffusion.** Les fichiers rangés
   avant le renommage (Blue Box `S01E26-34`) restent donc lisibles pendant la transition.
4. **Le gestionnaire fait foi.** `media.imported` porte `episodeGroupId` quand sorraa le dit
   (`""` = diffusion, absent = rien de connu, l'ordre gardé reste). Quand l'ordre change, les
   épisodes déjà indexés se relisent chez TMDB en tâche de fond
   (`indexer.RefreshShowEpisodeOrder`). Les anciens chemins d'un renommage (`previousPaths`)
   sont aussi signalés au moniteur, pour que la bibliothèque oublie l'ancien fichier.
5. **Fiche série :** `FetchLibraryShowSeasons` et `FetchLibrarySeasonEpisodes` construisent les
   saisons du groupe à partir des saisons de diffusion, renumérotées. Une saison du groupe ne
   reprend l'affiche, le résumé et la date d'une saison de diffusion que si elle commence à son
   épisode 1.
6. **Un épisode détenu est sorti, quoi qu'en dise TMDB.** Dans « Séries suivies », le prochain
   épisode est le premier que la bibliothèque n'a pas. Dans le programme, un épisode détenu que
   TMDB date plus tard se place à aujourd'hui. Les dates TMDB des autres restent telles quelles.

## Conséquences

- MediaHub doit relayer `episodeGroupId` et transformer chaque `renamed` de sorraa en
  `media.imported` avec `paths` et `previousPaths`. Tant qu'il ne le fait pas, Onyx garde
  l'ordre de diffusion et rien ne change.
- Onyx doit être déployé **avant** que l'utilisateur n'applique le renommage de Blue Box dans
  sorraa. Sinon un `S02E05` serait demandé à TMDB tel quel, et il n'y existe pas.
- Pas encore traité : le choix manuel de l'ordre dans « Corriger la fiche » ; le choix
  automatique sans gestionnaire (Sonarr) ; les statuts de demande par saison
  (`mediaHubSeasonStatuses`), qui restent numérotés comme la diffusion ; la « première » d'une
  saison du groupe, que le calendrier ne marque pas.
- Un groupe est gardé en cache 12 h. Si TMDB ne répond pas, la série retombe sur l'ordre de
  diffusion, sans erreur.
- La migration prend l'id 40 et non 39, déjà pris sur la branche fytroz. Les migrations se jouent
  par id manquant, donc l'ordre de fusion n'y change rien.

## Alternatives écartées

- **Un autre fournisseur pour les animés (AniList)** : l'utilisateur veut rester sur TMDB, et
  TMDB a déjà le bon découpage dans ses groupes.
- **Renuméroter la bibliothèque dans l'ordre de diffusion** : Onyx afficherait S01E30 pour un
  fichier nommé S02E05, l'inverse de ce que l'utilisateur demande.
- **Déduire seul le groupe à partir des fichiers** : c'est ambigu (« Seasons » et « Cours »
  couvrent tous deux une saison 2). Sorraa le sait déjà, d'après les releases qu'il télécharge.
