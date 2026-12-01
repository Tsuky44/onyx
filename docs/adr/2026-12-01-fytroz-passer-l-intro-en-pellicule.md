# « Passer l'intro » compte à rebours en pellicule

- **Statut :** accepté. Maquette animée « Intro 2 · Pellicule » choisie par l'utilisateur le
  2026-12-01. Vérifié par les tests de widget et sur des captures rendues par les tests ; **pas
  encore vu sur un appareil ni avec de vraies images de lecteur**.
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
3. **Au saut, l'image d'arrivée s'ouvre de la pastille au plein écran** (`SkipIntroArrival`, sur
   l'`Overlay`), tient un instant, puis s'efface sur le film. Elle s'ouvre à 96 % du compte à
   rebours : le lecteur retire la pastille à l'instant du saut, parfois une image avant la fin de
   son remplissage. Pressée à la main, la pastille ouvre l'arrivée aussi.
4. **La pellicule suit le compte à rebours, elle ne le tient pas.** Le saut reste celui
   d'`EpisodeNavigationController`. Sous le pointeur elle s'arrête ; il s'en va, elle repart du
   début (voir `2026-12-01-fytroz-episode-suivant-plein-cadre.md`, point 6).
5. **Sans de quoi défiler, la pastille d'avant.** Pas d'images pour ce fichier, un passage qui tient
   en moins de trois images, pas de compte à rebours (réglage éteint, ou gelé par une touche) : la
   capsule et son remplissage restent.
6. **Sous « réduire les animations », le saut coupe** : l'arrivée ne s'ouvre pas.

### Écarté

- **Les chevrons qui filent dans la capsule** (maquette 1) : plus simple, sur tous les fichiers,
  mais elle ne montre rien du film.
- **L'arc par-dessus une ligne du temps** (maquette 3) : un panneau trop grand pour un téléphone.
- **Flouter la pellicule pendant le défilement** : un flou par image sur un téléviseur d'entrée de
  gamme, pour un effet que la vitesse donne déjà.

## Conséquences

- L'image d'arrivée est une image de la barre de lecture (quelques centaines de pixels) étirée sur
  tout l'écran pendant moins d'une seconde. À vérifier sur un grand écran.
- Si le saut met plus d'une seconde à se poser (session HLS reconstruite), l'arrivée s'effaçait sur
  une image encore dans l'intro. **Remplacé** : l'image et le son s'éteignent avant le saut, l'arrivée
  s'ouvre et s'efface sur du noir, qui tient jusqu'à ce que la lecture ait atterri. Voir
  `2026-12-01-fytroz-l-intro-s-eteint-avant-le-saut.md`.
- La couleur de la capsule devient un jeton (`OnyxChromeTheme.skipIntroCapsule`).
