# « Passer l'intro » compte à rebours en pellicule

- **Statut :** accepté, la pellicule remplacée le 2026-12-02 : la fenêtre montre la suite du film
  (`2026-12-02-fytroz-la-pastille-montre-la-suite.md`). Maquette animée « Intro 2 · Pellicule » choisie par l'utilisateur le
  2026-12-01, moins son image d'arrivée en plein écran (point 3), retirée le même jour sur retour de
  l'utilisateur. Vérifié par les tests de widget ; ceux de cette correction, écrits sans Flutter sur la
  machine, **n'ont pas été lancés ici**.
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/player/widgets/onyx/onyx_skip_intro_button.dart`,
  `onyx_skip_intro_strip.dart` (nouveau), `onyx_controls_layer.dart`, `onyx_pointer_chrome.dart`,
  `onyx_handheld_chrome.dart`, `onyx_controls_rows.dart`, `onyx_chrome_theme.dart`,
  `playback/timeline_previews.dart`, `player_screen_chrome.dart`.

## Contexte

Quand l'intro se passe d'elle-même, la pastille se remplissait de gauche à droite pendant cinq
secondes, puis l'image coupait. Le remplissage dit combien de temps il reste, pas ce qui va se
passer : un saut dans le film. L'utilisateur a demandé une animation d'avance rapide pendant le
décompte, et a retenu celle où les images du passage défilent dans la pastille.

## Décision

1. **Pendant le compte à rebours, la pastille montre le passage qu'elle saute.** Une fenêtre y fait
   filer les images de la barre de lecture (`TimelinePreviews`), de celle où l'on est à celle où le
   saut arrive : lent au départ, vite au milieu, posé sur l'arrivée (`SkipIntroStripWindow`). Huit
   images au plus. À gauche, le libellé et les secondes qui restent ; au pied, un trait qui
   s'allonge.
2. **Rien de neuf n'est demandé au serveur.** `SkipIntroStrip.between` choisit les images entre les
   deux positions et les demande d'avance par `TimelinePreviews.prefetch`, une file servie après
   l'image sous le pointeur. L'arrivée est demandée la première.
3. **Retiré, puis revenu autrement** (`2026-12-01-fytroz-l-image-d-arrivee-sort-de-la-pastille.md`) :
   ce qui sort de la pastille est l'image exacte de l'arrivée, pas une image de la barre.
   **Les images de la barre restent dans la pastille.** Au saut, l'image d'arrivée s'ouvrait de la pastille
   au plein écran (`SkipIntroArrival`, sur l'`Overlay`). Sur de vraies images, c'était une miniature
   floue, sans le cadrage de la vidéo, et un autre plan que celui où la lecture se posait : on la voyait
   sauter. C'est désormais l'image du film qui s'éteint et revient ; voir « Correction » dans
   `2026-12-01-fytroz-l-intro-s-eteint-avant-le-saut.md`.
4. **La pellicule suit le compte à rebours, elle ne le tient pas.** Le saut reste celui
   d'`EpisodeNavigationController`. Sous le pointeur elle s'arrête ; il s'en va, elle repart du
   début (voir `2026-12-01-fytroz-episode-suivant-plein-cadre.md`, point 6).
5. **Sans de quoi défiler, la pastille d'avant.** Pas d'images pour ce fichier, un passage qui tient
   en moins de trois images, pas de compte à rebours (réglage éteint, ou gelé par une touche) : la
   capsule et son remplissage restent.
6. **Sous « réduire les animations », le saut coupe.**
7. **Le remplissage repart avec le passage** : un récap sauté débouche sur l'intro sans que la durée du
   compte à rebours ait changé, et la pastille restait pleine.

### Écarté

- **Les chevrons qui filent dans la capsule** (maquette 1) : plus simple, sur tous les fichiers,
  mais elle ne montre rien du film.
- **L'arc par-dessus une ligne du temps** (maquette 3) : un panneau trop grand pour un téléphone.
- **Flouter la pellicule pendant le défilement** : un flou par image sur un téléviseur d'entrée de
  gamme, pour un effet que la vitesse donne déjà.

## Conséquences

- Les images de la barre de lecture ne se montrent qu'en vignette : sous le pointeur et dans la
  pastille. `intro_skip_fade_guard_test.dart` refuse tout autre usage. L'image qui s'ouvre sur
  l'écran au saut vient d'ailleurs (`SkipArrival`).
- La couleur de la capsule devient un jeton (`OnyxChromeTheme.skipIntroCapsule`).
