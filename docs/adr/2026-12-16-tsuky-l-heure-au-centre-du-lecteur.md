# L'heure qu'il est, au milieu de la barre du haut du lecteur

- **Statut :** accepté. Demandé par l'utilisateur (2026-12-16) : un endroit du lecteur où lire
  l'heure qu'il est, « bien intégré », « pas trop gros », et pas sur téléphone. Choisi sur une
  maquette du lecteur actuel. Couvert par des tests de widget ; **pas encore vu sur un téléviseur
  ni sur un ordinateur**.
- **Date :** 2026-12-16
- **Portée :** `screens/player/widgets/onyx/onyx_chrome_clock.dart`, `onyx_top_row.dart`,
  `onyx_controls_rows.dart` (`_buildTvTop`), `onyx_pointer_chrome.dart` (`_buildPointerTop`),
  `player_screen_overlays.dart` (`_partyToastTop`), `test/onyx_chrome_clock_test.dart`.

## Contexte

Le lecteur ne disait l'heure qu'en pause, sur l'écran « Vous regardez »
(`2026-12-01-fytroz-pause-l-heure-decoupee-dans-l-image.md`), et en creux dans « Fin à »
(ADR-0163). Les places qu'on aurait pu lui donner sont déjà prises : le haut à droite par les
boutons (envoyer, diffuser, volume, image dans l'image, plein écran ; le verrou d'un écran tenu en
main), le bord droit d'un téléphone par la luminosité, la rangée des temps par le restant et
« Fin à », le dessus des boutons ronds par « Passer l'intro ». Le milieu de la barre du haut était
libre partout.

## Décision

1. **L'heure se pose au milieu exact de la barre du haut** d'un téléviseur et d'un écran à souris,
   dans le dessin de l'écran de pause (`PauseClock` : heures en blanc, minutes en gris, sans
   deux-points), à 1,3 fois le corps de la ligne de ce qu'on regarde : bien sous le logo.
2. **Pas sur un écran tenu en main**, téléphone ou tablette, à la demande de l'utilisateur.
3. **Elle apparaît et disparaît avec le chrome**, et ne bat (minuteur calé sur la minute) que
   tant qu'il est à l'image.
4. **`OnyxTopRow` mesure les boutons d'abord** et ne dessine l'heure que si elle laisse au logo
   au moins quatre fois sa hauteur, Retour compris ; le logo reçoit alors la place jusqu'à elle.
   Une fenêtre étroite perd l'heure plutôt que de la poser sur un bouton ou d'écraser le logo.
5. **L'annonce de « Regarder ensemble »**, posée en haut au centre, descend sous la barre du haut
   quand le chrome est à l'image (téléviseur et souris), pour ne pas couvrir l'heure.

## Écarté

- **Dans la rangée des temps** (« Il est 21:15 · Fin à 22:47 ») : l'heure s'y perdait parmi trois
  autres nombres.
- **En haut à droite** : déjà occupé par les boutons sur téléphone et à la souris.
- **Toujours affichée, chrome masqué** : un chiffre posé sur l'image pendant tout un film.

## Conséquences

- Aucune nouvelle chaîne : `Il est {0}` (lecteur d'écran) a déjà ses traductions FR/EN.
- Rien côté serveur ni contrat d'API.
