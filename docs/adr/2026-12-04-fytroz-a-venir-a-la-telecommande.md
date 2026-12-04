# « À venir » se parcourt à la télécommande comme l'accueil

- **Statut :** accepté. Vérifié par la carte de navigation
  (`app/test/calendar_tv_navigation_map_test.dart`), sur les deux systèmes de navigation ; **pas
  encore revu sur une Apple TV**.
- **Date :** 2026-12-04
- **Portée :** `app/lib/screens/calendar/widgets/calendar_display_view.dart` (la vue d'un
  téléviseur). Les autres vues du calendrier ne changent pas.
- **Précise** l'[ADR-0128](0128-une-fiche-de-televiseur-se-parcourt-ligne-par-ligne.md) :
  `TvRegion.sections` est fait pour une fiche, pas pour un onglet du shell.

## Contexte

Sur une Apple TV, l'onglet « À venir » ne se parcourait pas : Bas depuis la barre arrivait sur un
bouton du bandeau, et de là plus rien. Bas n'atteignait pas les rangées, Haut ne revenait pas aux
onglets.

Le bandeau était la seule `TvRegion.section` d'un `TvRegion.sections` posé autour de la page. Un
ensemble de sections tient son parcours vertical : Haut et Bas ne vont que d'une section à l'autre.
Les rangées et la barre du shell n'en étaient pas, donc elles n'existaient pas pour lui. De plus,
`TvSectionsScroll` cale une section à 36 px du haut de l'écran, sous la barre du shell.

## Décision

L'onglet suit le parcours ordinaire de l'accueil, sans `TvRegion.sections` :

- le bandeau est un `TvRegion.slide` : l'entrée de la page tant qu'il est à l'écran, comme le
  bandeau de l'accueil. Bas depuis la barre arrive sur son premier bouton, Haut en repart ;
- les rangées restent des `TvRegion.rail` : on y entre par la première affiche (ADR-0113) ;
- quand le focus revient au bandeau, la page remonte tout en haut (`_DisplayHero._showFromTop`), à
  l'allure d'un pas de focus (`AppMotion.move`). Le défilement automatique ne ramenait que le
  bouton, et laissait le bandeau coupé sous la barre.

## Conséquences

- Sous dpad (`ONYX_TV_NAV=dpad`, non livré), on entre dans le bandeau par son bouton le plus
  proche, comme sur l'accueil : ses boutons sont de Material, et rien n'y marque une entrée.
- Un prochain onglet du shell ne s'entoure pas d'un `TvRegion.sections` : ce parcours est celui des
  fiches, ouvertes en pleine page.
