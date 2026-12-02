# La pastille montre la suite, et c'est elle qui grandit

- **Statut :** accepté, point 1 complété le même jour (`2026-12-02-fytroz-l-avance-rapide-de-la-pastille.md`) :
  la fenêtre fait d'abord défiler le passage en avance rapide, l'arrivée n'en est plus que la
  dernière seconde. Demande de l'utilisateur du 2026-12-02 : la pastille « Passer l'intro » reste
  telle quelle ; l'image de sa fenêtre doit être la suite de la vidéo, et c'est elle qui grandit
  jusqu'à devenir l'image du film quand l'intro se passe. Écrit sans Flutter sur la machine : **ni
  compilé, ni joué, ni vu sur un appareil**.
- **Date :** 2026-12-02
- **Portée :** `app/lib/screens/player/widgets/onyx/onyx_skip_intro_peek.dart` (ex-
  `onyx_skip_intro_strip.dart`), `onyx_skip_intro_button.dart`, les trois chromes qui posent la
  pastille, `hooks/use_intro_skip_fade.dart`, `hooks/use_episode_navigation.dart`,
  `player_screen_flow.dart`, `player_screen_overlays.dart`, `widgets/skip_arrival_flight.dart`.
- **Remplace :** le point 1 de `2026-12-01-fytroz-passer-l-intro-en-pellicule.md` (la pellicule) et
  les points 3 et 4 de `2026-12-01-fytroz-l-image-d-arrivee-sort-de-la-pastille.md` (chargement
  pendant le compte à rebours, ouverture avant l'heure du saut).

## Contexte

La fenêtre de la pastille faisait défiler les images du passage sauté, de l'intro donc, et l'image
d'arrivée n'apparaissait qu'en dernière case. Elle s'ouvrait sur l'écran 430 ms avant la fin du
compte à rebours, pendant que la pastille disait encore « 1 ». L'utilisateur veut voir dans la
fenêtre ce qui vient après, et que ce soit cette image-là qui grandisse.

## Décision

1. **La fenêtre montre une seule image : celle où le saut arrive.** Plus de défilement. C'est l'image
   exacte que le serveur décode à la seconde (`SkipArrival`), en `BoxFit.cover` dans la fenêtre de
   124 × 44. Le dessin de la pastille ne change pas : verre, libellé, secondes, trait au pied.
2. **Elle se charge dès que le passage est connu**, pas au début du compte à rebours : à chaque
   position, l'écran demande l'image de chaque saut encore devant la lecture
   (`EpisodeNavigationController.skipTargets`, `_prepareSkipArrivals`). Une seule demande par cible.
   Quand la pastille se montre, sa fenêtre l'a déjà.
3. **Le temps qu'elle arrive, la vignette de la barre qui suit la cible** tient sa place, puis l'image
   exacte apparaît par-dessus en fondu. Pas celle de la cible même : une vignette est l'image clé
   d'avant sa seconde, et pouvait encore être l'intro. Seule l'image exacte sort de la fenêtre.
4. **Elle grandit au saut, pas avant.** Le compte à rebours arrivé à zéro, ou la pastille pressée,
   l'image part de toute la fenêtre et s'ouvre en 380 ms à la place exacte de l'image du film. La
   recherche ne part qu'une fois l'écran couvert. Pendant les deux dernières secondes du compte à
   rebours l'intro garde sa lumière, et seul le son s'éteint.
5. Le reste ne change pas : l'image tient jusqu'à ce que la lecture défile à l'arrivée, puis s'efface
   en 260 ms ; sans image prête, le fondu au noir.

### Écarté

- **Une vraie vidéo dans la fenêtre**, la suite qui joue en miniature : un second lecteur sur la cible,
  donc un second décodeur (matériel sur un téléviseur), et quatre moteurs à tenir. Hors de proportion
  pour une fenêtre de 124 pixels. L'image fixe est celle où la vidéo reprend, au pixel près.
- **Garder la pellicule et poser l'arrivée au bout** : ce qu'on voyait le plus longtemps était l'intro.

## Conséquences

- L'image est demandée plus tôt : dès que la lecture a ses images, une extraction par passage dont le
  saut automatique est allumé, même si quelqu'un le gèle ensuite. Un passage sans saut automatique, ou
  un fichier sans images de la barre, n'en demande aucune : sa pastille n'a pas de fenêtre.
- Sans réglage de saut automatique, la pastille reste la capsule simple, sans fenêtre : rien n'en
  grandit, la pastille pressée passe par le noir.
- À vérifier sur l'appareil : la fenêtre pleine dès l'apparition de la pastille, le trajet depuis la
  fenêtre à l'échelle d'un téléviseur, l'image tenue et la première image de la vidéo qui se
  superposent.
