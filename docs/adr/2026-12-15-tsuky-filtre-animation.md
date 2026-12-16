# Un filtre « Animation » dans Films, Séries et Demandes

- **Statut :** proposé. Rien n'est codé.
- **Date :** 2026-12-15
- **Portée (prévue) :**
  - Serveur : `handlers/library.go` (`GetMovies`, `GetShows` : chaque titre dit s'il est de
    l'animation), `indexer/genres.go` (genres lus juste après un scan), `server/README.md`.
  - App : `screens/library/library_filters.dart` et `screens/library/widgets/library_filters_panel.dart`
    (puce Animation, feuille des filtres sur téléviseur), `screens/requests/widgets/request_filter_bar.dart`
    (puce rapide), modèles de bibliothèque, `l10n/en.dart`.
  - Ni sorraa ni MediaHub ne changent.

## Contexte

1. On veut trouver et regarder les animés facilement, sans les chercher au milieu des films et des
   séries.
2. La langue d'origine ne suffit pas à reconnaître un animé : des plateformes comme Crunchyroll
   proposent aussi des œuvres chinoises, coréennes ou coproduites.
3. Onyx garde déjà les genres TMDB de chaque film et de chaque série, par identifiant, dans
   `media_genres` (ADR 2026-11-26-tsuky-statistiques-personnelles). Le genre Animation est le 16,
   pour les films comme pour les séries, et `tvGenreFold` ne le replie pas.
4. Films et Séries ont déjà un bouton « Filtres » à puces (vu, période, durée). Le filtrage se fait
   dans l'app, sur le catalogue entier que le serveur envoie déjà.
5. Demandes filtre déjà par genre TMDB (panneau Genres, `with_genres` dans `handlers/tmdb_discover.go`).
6. Deux autres pistes ont été écartées :
   - **ranger les animés dans un dossier à part** : sorraa ne connaît pas le genre, et il faudrait
     déplacer les fichiers déjà en place ;
   - **un onglet « Animés » activé par un réglage du compte** : un onglet de plus encombre la barre,
     surtout sur téléphone, et le réglage n'apportait rien qu'un filtre ne donne pas.

## Décision

1. **Un animé, c'est un titre du genre TMDB Animation (16).** Films et séries. Les films
   d'animation pour enfants en font partie : c'est voulu, la règle reste simple et sans exception.
   Pas de correction à la main.
2. **Pas d'onglet, pas de réglage.** La barre de navigation ne change pas, et aucun réglage
   n'apparaît dans *Mon compte*. Une bibliothèque déjà faite d'animés (un dossier « Animés »)
   garde son onglet, comme aujourd'hui.
3. **Une puce « Animation » dans les filtres de Films et de Séries**, à trois positions :
   - **Tout** (par défaut) : comme aujourd'hui ;
   - **Seulement l'animation** ;
   - **Sans animation**.

   Elle compte dans le nombre de filtres actifs et se retire avec les autres. Sur téléviseur, elle
   est dans la feuille des filtres.
4. **Une puce rapide « Animation » dans Demandes.** Elle coche le genre 16 dans le filtre Genres
   existant ; la recherche TMDB ne change pas.
5. **Le serveur dit, pour chaque titre des listes de films et de séries, s'il est de
   l'animation** (un booléen tiré de `media_genres`). L'app filtre sur ce booléen, sans nouvelle
   requête. Un titre dont le genre n'est pas encore connu compte comme non animé.
6. **Les genres d'un titre ajouté sont lus juste après le scan.** Aujourd'hui la tâche de fond peut
   attendre jusqu'à 30 minutes, et un animé tout juste ajouté échapperait au filtre pendant ce
   temps.

## Conséquences

- Une seule règle, sans réglage ni liste à tenir à jour, et aucune place prise dans la barre.
- Les films et les séries d'animation ne sont pas réunis au même endroit : on filtre dans Films,
  puis dans Séries.
- Certains titres seront classés comme animés alors qu'on ne les appellerait pas ainsi (films
  Pixar, dessins animés pour enfants). C'est accepté.
- Un titre que TMDB ne classe pas en Animation n'est pas pris par le filtre.
- Face à un serveur plus ancien, qui n'envoie pas le booléen, l'app cache la puce.

## Points ouverts

1. **Une rangée « Animés » sur l'accueil**, qui réunirait films et séries d'animation, pour plus
   tard si le besoin se fait sentir.
2. **Garder le choix de la puce** d'une visite à l'autre, ou revenir à « Tout » à chaque
   ouverture : suivre ce que font déjà les autres filtres de la bibliothèque.
