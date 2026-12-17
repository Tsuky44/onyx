# Un filtre « Animation » dans Films, Séries et Demandes

- **Statut :** accepté. Couvert par les tests Go (`server/handlers/animation_test.go`,
  `server/indexer/genres_test.go`) et Dart (`app/test/library_animation_filter_test.dart`,
  `app/test/request_filter_bar_test.dart`, `app/test/library_screen_tv_test.dart`). Pas encore vu
  tourner dans l'app ni sur un téléviseur.
- **Date :** 2026-12-15
- **Portée :**
  - Serveur : `models/models.go` (`Media.Animation`), `handlers/animation.go` (`markAnimation`),
    `handlers/library.go` (`GetMovies`, `GetShows`), `indexer/genres.go` (`wakeGenreFiller`),
    `indexer/indexer.go`, `indexer/show_resolve.go`, `indexer/manual_match.go`,
    `database/migrations.go` (migration 44), `server/README.md`, `contract/*.json`.
  - App : `models/media.dart` (`Media.isAnimation`), `models/request_catalog_filters.dart`
    (`animationGenre`, `toggleAnimation`), `screens/library/library_filters.dart`
    (`LibraryAnimationFilter`), `screens/library/library_screen.dart`,
    `screens/library/widgets/animation_filter_button.dart`, `widgets/catalog_header.dart`
    (`quickFilter`), `widgets/catalog_sort_capsule.dart` (`icon`, `semanticLabel`),
    `widgets/library_filters_panel.dart`, `screens/requests/widgets/request_filter_bar.dart`,
    `theme/app_icons.dart` (`animation`), `l10n/en.dart`.
  - Ni sorraa ni MediaHub ne changent.

## Contexte

1. On veut trouver et regarder les animés facilement, sans les chercher au milieu des films et des
   séries.
2. La langue d'origine ne suffit pas à reconnaître un animé : des plateformes comme Crunchyroll
   proposent aussi des œuvres chinoises, coréennes ou coproduites.
3. Onyx garde déjà les genres TMDB de chaque film et de chaque série, par identifiant, dans
   `media_genres` (ADR 2026-11-26-tsuky-statistiques-personnelles). Le genre Animation est le 16,
   pour les films comme pour les séries, et `tvGenreFold` ne le replie pas.
4. Films et Séries ont déjà un bouton « Filtres » (vu, période, durée). Le filtrage se fait dans
   l'app, sur le catalogue entier que le serveur envoie déjà.
5. Demandes filtre déjà par genre TMDB (capsule Genres, `with_genres` dans
   `handlers/tmdb_discover.go`).
6. Trois autres pistes ont été écartées :
   - **ranger les animés dans un dossier à part** : sorraa ne connaît pas le genre, et il faudrait
     déplacer les fichiers déjà en place ;
   - **un onglet « Animés » activé par un réglage du compte** : un onglet de plus encombre la barre,
     surtout sur téléphone, et le réglage n'apportait rien qu'un filtre ne donne pas ;
   - **reconnaître un animé à sa langue d'origine** : voir le point 2.

## Décision

1. **Un animé, c'est un titre du genre TMDB Animation (16).** Films et séries. Les films
   d'animation pour enfants en font partie : c'est voulu, la règle reste simple et sans exception.
   Pas de correction à la main.
2. **Pas d'onglet, pas de réglage.** La barre de navigation ne change pas, et rien n'apparaît dans
   *Mon compte*. Une bibliothèque déjà faite d'animés (un dossier « Animés ») garde son onglet.
3. **Le serveur dit, pour chaque titre des listes de films et de séries, s'il est de
   l'animation** : `animation: true`, absent sinon (`markAnimation`, une requête par liste).
   `models.Media` porte le champ ; les autres réponses le laissent absent. Un index
   `media_genres(genre_id, media_id)` sert cette requête (migration 44).
4. **Un choix Animation à trois positions dans Films et Séries** : Tous les titres (par défaut),
   Animation seulement, Sans animation.
   - bureau et téléphone : un bouton « Animation » dans l'en-tête, à côté de « Filtres »
     (`AnimationFilterButton`, l'icône seule sur téléphone), et une section du panneau des
     filtres. Il compte parmi les filtres posés et s'efface avec eux ;
   - téléviseur : une capsule à côté de celle du tri (`CatalogSortCapsule`) ;
   - le choix vit avec les autres filtres de l'écran : il revient à « Tous les titres » à la
     réouverture de l'onglet.
5. **Le choix n'apparaît que si la bibliothèque compte un titre d'animation**
   (`LibraryFilters.offersAnimation`). Un serveur plus ancien n'envoie jamais le champ : le choix
   n'y apparaît pas, sans capacité à annoncer. Sans titre d'animation, un choix resté posé est
   ignoré et ne vide pas la grille.
6. **Une capsule rapide « Animation » dans Demandes**, sur bureau et téléphone. Elle coche ou
   décoche le genre 16 parmi les Genres (`toggleAnimation`) ; la recherche TMDB ne change pas. Le
   téléviseur garde sa feuille des filtres, où Animation est l'un des genres.
7. **Les genres d'un titre identifié sont lus tout de suite.** L'indexeur réveille la tâche de
   fond (`wakeGenreFiller`) quand il ajoute un film ou une série reconnus par TMDB, ou quand une
   fiche est corrigée à la main. Sans cela, elle pouvait attendre jusqu'à 30 minutes, et un animé
   tout juste importé échappait au filtre. Tant que ses genres ne sont pas lus, un titre compte
   comme non animé.

## Conséquences

- Une seule règle, sans réglage ni liste à tenir à jour, et aucune place prise dans la barre.
- Les films et les séries d'animation ne sont pas réunis au même endroit : on filtre dans Films,
  puis dans Séries.
- Certains titres seront classés comme animés alors qu'on ne les appellerait pas ainsi (films
  Pixar, dessins animés pour enfants). C'est accepté.
- Un titre que TMDB ne classe pas en Animation n'est pas pris par le filtre.
- `animation` apparaît dans les contrats qui portent une fiche (`contract/*.json`), rempli par le
  générateur ; seules les listes de films et de séries le posent vraiment.
- Après la mise à jour, un serveur déjà rempli a ses genres : le filtre marche tout de suite. Un
  serveur sans clé TMDB n'a pas de genres, et le choix n'apparaît pas.

## Pour plus tard

- Une rangée « Animés » sur l'accueil, qui réunirait films et séries d'animation.
