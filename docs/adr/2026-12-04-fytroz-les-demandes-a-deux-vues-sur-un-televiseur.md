# L'onglet Demandes a ses deux vues sur un téléviseur aussi

- **Statut :** accepté. Vérifié par la carte de navigation
  (`app/test/requests_tv_navigation_map_test.dart`), sur les deux systèmes de navigation ; **pas
  encore revu sur une Apple TV**.
- **Date :** 2026-12-04
- **Portée :** `app/lib/screens/requests/requests_screen.dart`, `widgets/requests_header.dart`,
  `requests_in_flight_strip.dart`, `request_counters.dart`, `my_request_card.dart`,
  `widgets/requests_tv_toolbar.dart` et `request_tv_target.dart` (nouveaux).
- **Amende** l'[ADR du 2026-11-30](2026-11-30-fytroz-l-onglet-demandes-a-deux-vues-et-suit-ses-demandes.md),
  qui avait écarté « le sélecteur de vue sur un téléviseur » et gardé le point seul sur les affiches
  d'un téléviseur (point 4) : les deux arrivent ici.

## Contexte

Sur une Apple TV, l'onglet Demandes avait gardé l'ancien en-tête (`_buildTvHeader`) : le titre
« Demander », une phrase, et « Mes demandes » en bouton qui ouvrait un autre écran. Ni le sélecteur
« Découvrir / Mes demandes », ni le bandeau des demandes en cours, ni la pastille nommée des
affiches n'y étaient. L'ADR du 2026-11-30 l'avait laissé ainsi faute de l'avoir vu à la
télécommande.

## Décision

1. **Le même en-tête partout** (`RequestsHeader`) : le titre « Demandes », le sélecteur de vue et la
   recherche de la vue montrée. « Mes demandes » est une vue de l'onglet (`MyRequestsScreen`
   `embedded`), plus une page poussée. Le bandeau « Vos demandes en cours » et la pastille nommée
   des affiches sont montrés sur un téléviseur.
2. **L'en-tête défile avec le catalogue** au lieu d'être épinglé : épinglé, il prendrait à chaque
   rangée d'affiches une hauteur que l'écran d'un salon n'a pas. Dans « Mes demandes », il reste
   au-dessus de la liste, comme ailleurs.
3. **La barre du catalogue reste celle d'un téléviseur** (`RequestsTvToolbar`) : le type et le
   bouton « Filtres avancés », qui ouvre la feuille. Pas de capsules, pas de menu d'affichage, pas
   de bouton flottant (il n'est sur la ligne d'aucune affiche).
4. **Le sélecteur de vue garde le focus quand la vue change.** L'en-tête n'est pas au même endroit
   de l'arbre dans les deux vues : sans clé, le segment qu'on venait de choisir était détruit, et le
   garde-fou (`TvFocusGuard`) renvoyait le focus sur la barre du shell. Le sélecteur porte une clé
   globale (`RequestsHeader.viewsKey`) et suit l'en-tête. Hors téléviseur, son curseur glisse
   maintenant d'une vue à l'autre au lieu de sauter.
5. **Le parcours à la télécommande :**
   - dans le catalogue, le sélecteur est l'entrée de la page tant qu'il est à l'écran
     (`TvRegion.slide`, comme le bandeau de l'accueil) : Bas depuis la barre arrive sur
     « Découvrir », la vue montrée. Dans « Mes demandes », la mémoire de l'onglet rend la demande
     qu'on avait quittée ;
   - la barre du catalogue et les compteurs de « Mes demandes » sont des `TvRegion.rail` : on y
     entre par « Tout » et par « Toutes » (ADR-0113). Une demande prend toute la largeur, et Haut
     depuis elle tombait sur le compteur du milieu ;
   - les cartes (bandeau, compteurs, demandes) sont des `TvFocusable` avec l'anneau de focus
     (`RequestTvTarget`). C'étaient des `InkWell` de Material, dont le focus n'est qu'un voile ;
   - les décisions d'une demande (« Supprimer », « Refuser », « Approuver ») sortent du parcours
     directionnel (`RequestTvActions`) : droite y entre depuis la carte, gauche en ressort, comme
     les icônes d'une ligne d'épisode (`EpisodeTile`). Haut depuis une demande tombait sur
     « Supprimer » de celle du dessus.

## Écarté

- **Épingler l'en-tête sur un téléviseur**, comme ailleurs : voir le point 2.
- **Entrer dans la page par la première carte** (l'entrée ordinaire, en haut à gauche) : le
  sélecteur, à droite du titre, n'était alors atteint qu'en remontant, et rien ne montrait
  « Mes demandes » à l'arrivée.
- **Les capsules de filtres sur un téléviseur** : la feuille reste l'entrée des filtres d'un
  téléviseur (`requests_screen_tv_test.dart`), et ce changement ne la touche pas.

## Conséquences

- Sous dpad (`ONYX_TV_NAV=dpad`, non livré), la page n'est pas une zone : Bas depuis la barre
  arrive sur la cible la plus proche sous l'onglet, et « Mes demandes » n'a pas de mémoire d'onglet.
- Sans demandes du compte relayées par le serveur, il n'y a pas de sélecteur : la page garde son
  entrée ordinaire, sur « Tout ».
- La puce « Filtres avancés actifs » garde sa croix de Material, peu lisible au focus.
- Le mode page de `MyRequestsScreen` (hors `embedded`) n'a plus d'appelant dans l'app : seul
  `my_requests_test.dart` le monte encore.
- Tests : `requests_tv_navigation_map_test.dart` (les deux vues, le focus gardé, l'anneau, les
  boutons d'une carte), `requests_screen_tv_test.dart` (la barre d'un téléviseur).
