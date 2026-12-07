# Les listes se rangent par catégories, et leur tri se lit dans les deux sens

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-06 (« dans les listes il faudrait
  pouvoir mettre des catégories, en mode Phase 1, Phase 2, et les ranger comme on veut » ; « on ne
  peut pas trier en croissant / décroissant, c'est forcément décroissant »), sur maquettes
  validées. Vérifié par les tests du serveur et de l'app et par des captures rendues (bureau,
  téléphone) ; **pas encore vu sur un appareil**.
- **Date :** 2026-12-06
- **Portée :** `server/watchlists/sections.go` (nouveau), `server/handlers/watch_list_sections.go`
  (nouveau), `server/database/migrations.go` (migration 38), `server/watchlists/progress.go`,
  `contract/watch_list*.json` ; `app/lib/screens/lists/` (`list_detail_view.dart`,
  `list_section_actions.dart`, `list_order_store.dart`, `hooks/drag_auto_scroll.dart`,
  `widgets/list_sections_sliver.dart`, `widgets/list_section_header.dart`,
  `widgets/list_organize_bar.dart`, `widgets/list_section_dialogs.dart`),
  `app/lib/providers/watch_lists_provider.dart`.
- **Points 8 et 10 remplacés** par l'ADR `2026-12-07-fytroz-ranger-une-liste-vise-la-categorie`
  (comment on glisse, comment on crée une catégorie).
- **Complète** l'ADR-0070 (listes de lecture), l'ADR-0127 (qui remplit une liste) et l'ADR-0160
  (onglets et gestion en lot du détail d'une liste).

## Contexte

Une liste était une suite plate de titres, du dernier ajout au premier. Une saga ne s'y rangeait
pas par chapitres, et personne ne choisissait l'ordre : seul celui de l'ajout existait. Le tri
proposait quatre choix figés (« Ajoutés récemment », « Ajoutés en premier », « Titre », « Année »),
l'année toujours de la plus récente à la plus ancienne, le titre toujours de A à Z.

## Décision

1. **Une catégorie est une ligne du serveur** (`watch_list_sections` : liste, nom, position), pas
   une étiquette de l'app. Une liste partagée montre les mêmes catégories à tous ceux qui la
   lisent. Chaque titre porte `section_id` (nul : hors catégorie) et `position`, sa place dans
   l'ordre choisi à la main. La migration donne aux titres déjà là l'ordre de leur ajout.
2. **Qui peut remplir la liste la range** : son propriétaire et les invités qui la remplissent
   (ADR-0127). Pas de droit nouveau. Celui qui la voit seulement lit les catégories.
3. **Deux écritures suffisent à tout ranger.** `PUT /api/lists/:id/items` range des titres dans une
   catégorie, dans l'ordre donné, à la suite de ceux qu'elle garde : nommer toute la catégorie la
   réordonne, n'en nommer qu'une partie range à la fin. C'est la même route pour « Ranger dans… »
   et pour une affiche glissée. `PUT /api/lists/:id/sections` range les catégories. Le serveur
   renumérote, l'app ne calcule aucune position.
4. **Supprimer une catégorie ne retire rien de la liste** : ses titres repassent hors catégorie.
   La fenêtre de confirmation le dit ; une catégorie vide part sans question.
5. **Le prochain titre suit l'ordre de la liste** : les catégories dans leur ordre, puis ce qui
   n'en a pas. « Lire » lance donc le premier non vu de la Phase 2 quand la Phase 1 est finie.
   Tant que personne n'a rangé la liste, c'est l'ordre de l'ajout, comme avant.
6. **Le tri est un critère et un sens.** Critères : ordre de la liste, date d'ajout, titre, année.
   Le sens se dit dans les mots du critère (« A → Z », « Plus récents d'abord »). L'ordre de la
   liste n'a pas de sens à inverser. Le tri range à l'intérieur de chaque catégorie, l'ordre des
   catégories ne bouge pas. Sans tri choisi, la liste garde son ordre d'avant : derniers ajouts en
   tête.
7. **Le tri est un réglage d'affichage, retenu par liste sur l'appareil** (`ListOrderStore`,
   préférences locales, par serveur). Il ne monte pas au serveur : deux personnes lisent la même
   liste chacune dans son tri, alors que l'ordre choisi à la main, lui, est commun.
8. **« Organiser la liste »** (menu « ⋯ ») est un mode, comme la sélection : toute la liste, dans
   son ordre, sans onglet ni tri pour en cacher une partie. Chaque en-tête porte monter,
   descendre, renommer, supprimer. Une affiche glissée sur une autre prend sa place, sur un
   en-tête elle va à la fin de la catégorie ; la page défile quand le pointeur approche d'un bord.
   Au doigt, l'appui long saisit l'affiche. Hors de ce mode, « Ranger dans… » (menu de l'affiche,
   barre de sélection) fait le même rangement sans glisser.
9. **Un téléviseur lit, il ne range pas.** Les catégories et le tri s'y lisent ; « Organiser » ne
   s'y propose pas, et les en-têtes n'y prennent pas le focus : un arrêt de plus par catégorie
   ralentirait la télécommande. « Ranger dans… » y reste, par la sélection.
10. **L'app n'a pas pris de dépendance pour glisser** : `Draggable` et `DragTarget` de Flutter.
    Une grille réordonnable du commerce ne sait pas faire passer une affiche d'une grille à
    l'autre, ce qui est tout le sujet.

## Conséquences

- Capacité `watch_list_sections` sur `/api/ping`. Sans elle (serveur plus ancien), l'app ne montre
  ni « Organiser », ni « Ranger dans… », ni le critère « Ordre de la liste » ; le sens du tri, lui,
  marche partout.
- `GET /api/lists/:id` renvoie `sections`, et chaque titre `section_id` et `position` : les
  fichiers de contrat `watch_list.json`, `watch_list_item.json` et `watch_list_section.json`
  suivent.
- Bornes : 50 catégories par liste, 60 caractères par nom, deux catégories d'une liste ne portent
  pas le même nom à la casse près (`409`).
- Les catégories repliées ne sont pas retenues : la liste se rouvre dépliée.
- Un titre déplacé vers une autre liste (« Déplacer vers… ») y arrive hors catégorie, à la fin.
- Pas de rangement au clavier seul en mode Organiser : les flèches des en-têtes et « Ranger
  dans… » couvrent ce cas, sans l'ordre fin à l'intérieur d'une catégorie.
