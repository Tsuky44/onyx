# L'avance rapide de la pastille, et plus d'anneau au saut

- **Statut :** accepté. Demande de l'utilisateur du 2026-12-02, après la fenêtre qui ne montrait que
  l'arrivée : « il manque le défilement d'image en mode accéléré, et ensuite il y a encore un petit
  chargement ». Écrit sans Flutter sur la machine : **ni compilé, ni joué, ni vu sur un appareil**.
- **Date :** 2026-12-02
- **Portée :** `app/lib/screens/player/widgets/onyx/onyx_skip_intro_peek.dart`,
  `onyx_skip_intro_button.dart`, les trois chromes qui posent la pastille,
  `hooks/use_intro_skip_fade.dart`, `hooks/player_controller_hls.dart`, `use_player_controller.dart`,
  `player_screen.dart`, `player_screen_chrome.dart`, `player_screen_flow.dart`.
- **Complète :** `2026-12-02-fytroz-la-pastille-montre-la-suite.md`, dont le point 1 (une seule image)
  devient la dernière seconde du compte à rebours.

## Contexte

La fenêtre montrait l'image d'arrivée pendant tout le compte à rebours : on ne voyait plus qu'on
avançait. Et après l'envol, un anneau d'attente passait sur le film qui reprenait. Deux causes :
l'anneau s'allumait sous l'image d'arrivée pendant la recherche, et il s'efface en fondu
(`AppMotion.standard`), donc il restait visible quand l'image rendait l'écran. Ensuite mpv se dit
encore « en tampon » jusqu'à deux secondes après être reparti, alors que l'image défile.

## Décision

1. **La fenêtre fait défiler le passage sauté en avance rapide.** Ce sont les vignettes de la barre,
   de la position au départ du compte à rebours jusqu'à la dernière avant la cible (`fastForward`,
   douze au plus). Elles se succèdent sur place, plein cadre dans la fenêtre, au rythme du
   remplissage de la pastille (`stepAt`) : lentes au départ, vite au milieu. Une vignette absente
   laisse la précédente à l'écran. Toutes sont posées d'un coup dans un `IndexedStack`, donc décodées
   dès leur arrivée : passer à la suivante ne charge rien.
2. **L'avance rapide finit avant le compte à rebours** (`run`, 80 %). La dernière seconde montre
   l'image exacte de l'arrivée, celle qui grandit au saut. Pastille pressée en pleine avance, c'est
   elle qui grandit quand même : une vignette n'a ni l'instant ni le cadrage du film.
3. **Sous la souris, l'avance rapide s'arrête avec le compte à rebours.** Elle repart du début, et de
   la position du moment, quand la souris s'en va. En mode léger et sous « réduire les animations »,
   rien ne défile : l'arrivée seule.
4. **L'anneau ne se montre pas derrière un saut couvert** (`holdsScreen`, noir ou image d'arrivée).
5. **L'écran ne se rend qu'une fois le moteur reparti** : l'horloge a défilé de `playedOn` à
   l'arrivée, et le moteur ne dit plus attendre (`IntroSkipFade.waiting`). La garde de 6 s rend
   l'écran quoi qu'il arrive.
6. **La recherche du saut se fait en silence** (`seekToAbsoluteSeconds(quiet: true)`) : c'est la
   fenêtre de deux secondes qui existait déjà derrière un changement de source préparé. Un tampon
   annoncé dans ce délai n'allume l'anneau que si le film n'avance pas sur sa dernière seconde
   (regardé avant, le saut lui-même passait pour un film qui avance). Le silence suit la recherche
   jusqu'à l'ouverture d'une session HLS reconstruite, sans quoi le changement de qualité affiché
   tenait l'écran couvert jusqu'à la garde.
7. **L'écran se redessine quand le fondu rend l'image**, et la sortie du lecteur voit l'attente du
   moteur même cachée (`_engineWaits`).

### Écarté

- **Une pellicule qui glisse** (la première version) : l'œil suit le glissement, pas les images. Sur
  place, c'est une avance rapide.
- **Retarder l'anneau de quelques centaines de millisecondes partout** : cela changerait toutes les
  attentes du lecteur pour un seul cas.

## Conséquences

- Les vignettes du passage sont demandées à l'apparition de la pastille. Arrivées tard, l'avance
  rapide saute des images. Sans aucune, la fenêtre reste sombre jusqu'à l'arrivée.
- Derrière un saut au noir (pas d'image d'arrivée), une session HLS lente reste noire jusqu'à 6 s
  sans anneau.
- Un vrai tampon vide dans les deux secondes après le saut n'allume l'anneau qu'au bout de ces deux
  secondes.
- À vérifier sur l'appareil : le rythme de l'avance rapide, plus aucun anneau au retour du film sur
  mpv, ExoPlayer, AetherEngine et webOS.
