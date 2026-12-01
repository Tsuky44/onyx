# L'onglet Demandes a deux vues et suit ses demandes

- **Statut :** accepté. Maquettes « Onyx Demandes » (Découvrir, Mes demandes, Demander une série,
  téléphone) validées par l'utilisateur le 2026-11-30, qui a ensuite demandé de retirer « Ouvrir
  MediaHub » et d'ajouter une recherche à « Mes demandes ». Vérifié par les tests de widget et sur
  des captures rendues par les tests (bureau, grand écran, tablette, téléphone) ; **pas encore vu
  sur un appareil ni contre un vrai MediaHub**.
- **Date :** 2026-11-30
- **Portée :** `app/lib/screens/requests/requests_screen.dart`, `my_requests_screen.dart`,
  `request_stage.dart` (nouveau), `widgets/requests_header.dart`, `requests_view_switch.dart`,
  `requests_in_flight_strip.dart`, `request_search_field.dart`, `request_stepper.dart`,
  `request_counters.dart`, `pinned_header_backdrop.dart`, `hooks/filter_bar_watch.dart`,
  `app/lib/widgets/global/drop_entrance.dart` (nouveaux), `widgets/my_request_card.dart`, `request_status_dot.dart`,
  `request_media_card.dart`, `request_filter_bar.dart`, `request_season_picker_sheet.dart`,
  `app/lib/providers/media_requests_provider.dart`, `app/lib/models/my_request.dart`. Hors
  téléviseur, sauf le choix des saisons.
- **Amende** l'[ADR-0131](0131-les-filtres-des-demandes-sont-des-capsules-au-dessus-de-la-grille.md) :
  le sélecteur Tout / Films / Séries et le menu d'affichage rejoignent la rangée de capsules.
  **Garde** l'[ADR-0132](0132-un-bouton-filtres-flottant-et-sa-feuille-sur-les-demandes.md) : le
  bouton flottant et sa feuille restent, et le téléphone n'a toujours pas de capsules.
- **Revient** sur un point de l'[ADR-0090](0090-se-connecter-a-mediahub-avec-son-compte-onyx.md) :
  le bouton « Ouvrir MediaHub » de « Mes demandes » est retiré.

## Contexte

« Mes demandes » était un bouton de texte au bout du titre de l'onglet, qui ouvrait un autre écran.
Rien, dans le catalogue, ne disait qu'une demande avançait : il fallait y aller pour le savoir. Sur
une affiche, le statut était un point de couleur sans légende (vert, jaune, demi-jaune, blanc), que
rien ne distingue pour qui confond le vert et le jaune. Dans « Mes demandes », une pastille
« Approuvée » ne disait pas ce qui restait à venir, et la liste mêlait tout dans l'ordre d'arrivée.
Le choix des saisons ne montrait que les saisons encore à demander : la liste commençait à la
saison 3 sans dire que les deux premières étaient là.

## Décision

1. **Deux vues sous un en-tête** (`RequestsHeader`) : le titre « Demandes », le sélecteur
   « Découvrir / Mes demandes » (`RequestsViewSwitch`) et la recherche de la vue montrée. « Mes
   demandes » porte le nombre de demandes encore en route. Un serveur qui ne relaie pas les demandes
   du compte n'a qu'une vue, sans sélecteur. `MyRequestsScreen` prend un mode `embedded` : la même
   classe sert la vue de l'onglet et la page d'un téléviseur. L'en-tête reste en haut pendant le
   défilement (`PinnedHeaderSliver`, demandé le 2026-11-30) : la page commence sous la barre du
   shell, comme le calendrier. Quand il ne tient pas sur une ligne (téléphone, tablette), le titre
   part au défilement et seuls le sélecteur et la recherche restent ; le bandeau et la barre des
   filtres défilent.
   Sur grand écran, le bouton flottant des filtres (ADR-0132) **n'entre que quand la barre des
   filtres est passée sous l'en-tête** (mesurée à la fin de chaque image de défilement), et repart
   quand elle revient : tant que la barre se voit, il ferait double emploi. Il arrive du bord droit
   comme la goutte des saisons (`DropEntrance`, ressort `SeasonSpring.grow`, ADR-0092) : étiré dans
   le sens de sa course, il dépasse sa place, revient et se pose rond ; il repart plus sec, sans
   rebond. 700 ms à l'arrivée, hors de la plage 180-280 ms comme la goutte qu'il reprend ; sous
   « réduire les animations » et en mode léger, un fondu sur place. Le panneau des filtres ouvert se
   referme (il glisse et s'efface) quand la barre revient sous l'en-tête. Sur téléphone en portrait,
   où il n'y a pas de capsules, il reste à l'écran : un bouton des filtres dans la barre du haut a
   été proposé et écarté par l'utilisateur (2026-12-01). En paysage, les capsules sont en haut et
   la règle du bureau s'applique.
2. **Un bandeau « Vos demandes en cours »** (`RequestsInFlightStrip`) en tête du catalogue : les
   trois demandes les plus avancées, avec une barre et une phrase ; sur téléphone, la plus avancée
   et le compte des autres. Les demandes du compte vivent dans `MediaRequestsProvider`
   (`mine`, `inFlight`, `refreshMine`), relues à l'ouverture, au retour d'une fiche, après une
   demande et après une décision de modération.
3. **Une seule barre** pour ce qui restreint la grille : le type, les capsules, le tri, l'affichage
   (`RequestFilterBar.leading` et `trailing`). Sous 1180 px de large, elle se replie en deux lignes
   (le type et l'affichage, puis les capsules) ; sur téléphone, rien ne change (ADR-0132).
4. **La pastille d'une affiche dit son statut** (`RequestStatusDot.labelled`) : « Disponible »,
   « Partiel », « Demandé », « À venir », ou l'avancement chiffré quand le compte télécharge ce
   titre. Le point seul reste ailleurs (recherche, mur du téléviseur).
5. **Le parcours d'une demande** (`RequestTimeline`, `RequestStepper`) : demandée, approuvée,
   téléchargée, disponible. Une fonction pure lit les quatre étapes du statut ; la carte les dessine
   à la place de la pastille tant que la demande est en route. L'état d'une étape se lit à sa forme
   (cochée, icône, cerclée, creuse), pas à sa seule couleur.
6. **« Mes demandes » est rangée** : des compteurs par famille qui servent de filtre
   (`RequestCounters`), des groupes (en cours, en attente d'une décision, terminées), une recherche
   par titre, et les demandes terminées repliées au-delà de cinq. Qui modère voit d'abord ce qui
   attend sa décision.
7. **Le choix des saisons montre toutes les saisons** : celles qu'on ne peut plus demander restent,
   éteintes, avec leur état ; le pied dit ce qui part (« 2 saisons · 20 épisodes ») et le bouton le
   compte (« Demander 2 saisons »).
8. **« Ouvrir MediaHub » est retiré** de « Mes demandes », à la demande de l'utilisateur : l'écran
   montre désormais lui-même ce qu'on allait y chercher. `ApiClient.openMediaHubTicket` et le
   contrat `mediahub_sso` restent : le serveur sert toujours la route.

## Écarté

- **Les maquettes montraient plus que ce que le serveur donne.** Sont restés hors de ce changement,
  faute de donnée : une rangée « Tendances » (le catalogue n'a qu'une liste, triée), le choix de la
  qualité et la taille estimée d'une demande, le suivi automatique d'une saison en cours, la vitesse
  et le temps restant d'un téléchargement dans la liste (`MyRequest` ne porte que le pourcentage),
  « Masquer ce que j'ai déjà ».
- **Un bouton « Demander » au survol d'une affiche.** L'affiche entière est déjà une cible, et une
  série demande ses saisons : le geste reste dans la fiche.
- **Le sélecteur de vue sur un téléviseur.** L'en-tête d'un téléviseur est resté tel quel
  (`_buildTvHeader`) : son focus est épinglé par `requests_screen_tv_test.dart`, et rien de ceci n'a
  été vu à la télécommande.

## Conséquences

- `MyRequestCard` calcule la place du parcours d'après sa propre largeur
  (`labelsFromStacked`, `labelsFromWide`, `labelsFromModerated`) : un `LayoutBuilder` sous
  l'`IntrinsicHeight` de la carte lève une exception.
- La barre de progression d'une demande annonce un nombre nu aux lecteurs d'écran : « 40 % » faisait
  lever l'arbre d'accessibilité.
- `OnyxFilterChip` abrège son nom au lieu de déborder quand sa rangée est plus étroite que lui.
- Tests : `requests_views_test.dart` (vues, bandeau, barre, pastilles, téléphone),
  `my_requests_test.dart` (parcours, compteurs, familles, recherche, repli),
  `request_season_picker_test.dart` (saisons éteintes, pied, « Tout ce qui manque »).
