# Une saison se range seule dans une liste

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-07 (« sur les listes j'aimerais qu'on
  puisse mettre une saison dans une phase ou entre une série ou film, faire un peu ce qu'on veut,
  et que pareil l'IA puisse le faire aussi et le proposer » ; puis « quand on ajoute avec l'IA
  faut qu'on puisse remplacer les séries déjà présentes dans la liste »). Vérifié par les tests du
  serveur et de l'app, et par deux vraies demandes au service sans clé (voir Conséquences). Pas
  encore vu sur un appareil.
- **Date :** 2026-12-07
- **Portée :** `server/database/migrations.go` (migration 41), `server/watchlists/` (`items.go`,
  `read.go`, `progress.go`, `batch.go`), `server/handlers/watch_list_seasons.go`,
  `server/handlers/watch_lists.go`, `server/handlers/watch_list_batch.go`,
  `server/handlers/list_assistant.go`, `server/listassistant/` (`draft.go`, `resolve.go`) ;
  `app/lib/models/watch_list.dart`, `app/lib/models/list_assistant.dart`,
  `app/lib/screens/lists/add/list_add_seasons.dart`, `app/lib/screens/lists/add/list_add_panel.dart`,
  `app/lib/screens/lists/widgets/list_item_card.dart`,
  `app/lib/screens/lists/assistant/list_assistant_proposal.dart`,
  `app/lib/screens/library/show_opening.dart`, `app/lib/navigation/play_link.dart`.
- **Complète** l'ADR-0070 (les listes), l'ADR-0159 et l'ADR-0162 (« vu » et progression décidés par
  le serveur), l'ADR `2026-12-06-fytroz-les-listes-se-rangent-par-categories` et l'ADR
  `2026-12-07-fytroz-un-assistant-compose-une-liste`.

## Contexte

Un élément de liste était un film ou une série entière. Une saga comme le MCU se regarde pourtant
saison par saison : la saison 1 de Loki après un film, la saison 2 deux phases plus loin. La série
entière ne pouvait occuper qu'une place.

## Décision

1. **Un élément peut être une saison d'une série** : `watch_list_items.season_number`, 0 pour le
   titre entier. La série et chacune de ses saisons sont des éléments distincts (les deux index
   uniques portent la saison), qui se rangent, se déplacent et se retirent comme les autres. Pas
   d'épisode seul : la demande parle de saisons, et un épisode se range mal par son affiche.
2. **0 veut dire « la série entière »**, donc les épisodes spéciaux (saison 0 de TMDB) ne se
   rangent pas seuls. Alternative écartée : une colonne nullable, pour un cas que personne n'a
   demandé et qui compliquerait chaque comparaison.
3. **Une saison garde le titre et l'affiche de sa série**, et dit son numéro : pastille
   « Saison 2 » sur l'affiche (elle reste lisible pendant qu'on range la liste), « Loki · Saison 2 »
   là où le titre est seul. Pas d'affiche de saison : il faudrait la demander à TMDB pour chaque
   élément, et la série se reconnaît mieux à la sienne.
4. **Le serveur décide de ce qu'une saison a de vu et de présent.** Elle n'est « sur le serveur »
   que s'il a au moins un épisode de cette saison, même quand la série est là pour d'autres
   (`resolvedItems`) ; « vu », le compte d'épisodes et le prochain épisode ne regardent que ses
   épisodes (`progress`). La série entière continue de compter tous les siens.
5. **Lire une saison lance son prochain épisode** : la fiche de la série s'ouvre sur cette saison
   (`ShowDetailScreen.season`) et, en lecture directe, reprend dans la saison, sinon à son premier
   épisode pas terminé, sinon au premier (`show_opening.dart`, sorti de l'écran pour se tester et
   pour le garder sous 800 lignes).
6. **« Ajouter » déplie les saisons d'une série** (`GET /api/list-seasons`) : celles de TMDB, chacune
   disant si le serveur l'a, à défaut celles du serveur. La route ne demande pas le droit de
   demander un titre, contrairement à `/api/requests/media/:id`. Une série du serveur s'ajoute par
   sa fiche même pour une saison absente : l'élément garde ainsi l'affiche de la série.
7. **L'assistant propose des saisons** : `"season"` dans sa réponse, que la consigne lui demande
   quand on le lui demande ou quand l'ordre place une saison entre d'autres titres. Le serveur
   vérifie que TMDB connaît la saison (une saison inventée est écartée et comptée comme un titre
   inconnu), retire la saison qu'un modèle prête à un film, et lit « Season 2 » comme 2.
8. **Les saisons proposées peuvent remplacer la série entière déjà dans la liste.** Sans cela, la
   série découpée restait en double à côté de ses saisons. L'ajout groupé l'accepte
   (`replace_series`), dans la même transaction, et rend ce qu'il a retiré : l'annulation remet la
   série dans sa catégorie et à son rang. L'app le propose coché, par une case sous la proposition
   qui nomme la série. Ce qui revient à l'annulation repasse par les contrôles d'un ajout (fiche du
   serveur relue, affiche réduite à un chemin TMDB) : le corps vient de l'app.
9. **Capacité `watch_list_seasons`.** Une app à jour devant un vieux serveur ne propose pas les
   saisons ; une vieille app devant un serveur à jour affiche une saison comme sa série (deux
   affiches identiques), sans rien casser.

## Conséquences

- Une liste peut contenir « Loki », « Loki · Saison 1 » et « Loki · Saison 2 ». Le bouton « Ajouter
  à une liste » d'une fiche ne regarde que la série entière.
- Le remplacement ne touche que les séries dont des saisons entrent. Les titres déjà dans la liste
  restent où leurs auteurs les ont rangés : une proposition ne les déplace toujours pas.
- Une série remise par l'annulation retrouve sa place, pas sa date d'ajout.
- Vérifié auprès du service sans clé le 2026-12-07 : « La phase 4 du MCU dans l'ordre de sortie,
  films et séries, chaque saison à sa place » rend 18 titres dont 9 saisons à leur rang ; « Les
  meilleures séries de science-fiction des années 2010 » rend 15 séries entières, sans saison.
