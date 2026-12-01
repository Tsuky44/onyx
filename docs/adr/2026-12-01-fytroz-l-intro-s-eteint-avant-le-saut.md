# L'intro s'éteint avant de se passer

- **Statut :** accepté, corrigé le même jour : rien d'autre que la vidéo et le noir ne se voit pendant
  le saut (voir « Correction »). Complété par
  `2026-12-01-fytroz-l-image-d-arrivee-sort-de-la-pastille.md` : quand l'image exacte de l'arrivée est
  prête, c'est elle qui couvre la vidéo, et le noir décrit ici reste le repli. Demande de l'utilisateur du 2026-12-01 : au moment du saut
  automatique, l'image et le son ont déjà disparu en fondu. Écrit sans Flutter sur la machine :
  **ni compilé, ni joué, ni vu sur un appareil**.
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/player/hooks/use_intro_skip_fade.dart` (nouveau),
  `widgets/intro_fade_veil.dart` (nouveau), `playback/gained_volume.dart` (nouveau),
  `playback/playback_session.dart` et ses quatre moteurs, `hooks/use_episode_navigation.dart`,
  `player_screen*.dart`, `widgets/onyx/onyx_skip_intro_button.dart`.

## Contexte

Le saut automatique de l'intro (`2026-12-01-fytroz-passer-l-intro-en-pellicule.md`) montre où il
va : la pellicule défile, puis l'image d'arrivée s'ouvre de la pastille au plein écran. Mais l'image
et le son de l'intro tenaient jusqu'à la dernière seconde, et le saut les coupait net. L'arrivée
s'ouvrait par-dessus un générique en pleine musique.

## Décision

1. **Les deux dernières secondes du compte à rebours éteignent l'image et le son**, d'une courbe qui
   part et se pose en douceur (`AppMotion.revealFade`). Tous deux ont fini 300 ms avant le saut, qui
   part donc d'un noir complet. Le récap suit la même règle.
2. **Le fondu suit le compte à rebours, il ne le tient pas.** `IntroSkipFade` écoute
   `EpisodeNavigationController`, qui garde le saut. Une classe de `hooks/`, sans écran ni moteur, que
   l'écran prévient : compte à rebours (`follow`), saut (`beginSkip`), position (`notePosition`),
   interruption (`interrupt`), départ (`cut`).
3. **L'image s'éteint sous un voile noir**, posé sur la vidéo et ses sous-titres, sous la pastille et
   tout le chrome. Un aplat dont l'alpha change : il recouvre aussi bien une texture qu'une surface du
   système (mpv sous Windows à travers son trou, `SurfaceView`, vue Apple, `<video>`), comme le font
   déjà le voile de changement de qualité et le cache de démarrage.
4. **Le son s'éteint par un gain, jamais par le volume.** `PlaybackSession.setGain` multiplie le
   volume choisi, que `GainedVolume` tient à part : le curseur, la coupure du son (`M`), l'épisode
   suivant qui hérite du volume lisent toujours celui de la personne. Rien n'est enregistré, rien n'est
   envoyé à une séance. Un pas toutes les 60 ms, soit une trentaine d'appels au moteur pour un fondu.
   L'instance mpv, mise en commun, est rendue à son volume avant de retourner au vestiaire.
5. **Le noir et le silence tiennent jusqu'à la vraie image d'arrivée**, 6 s au plus : la lecture est
   sortie du passage **et** son horloge y a défilé de 100 ms sans à-coup. Ensuite l'image et le son
   reviennent en 260 ms. Une position seule ne prouve rien : une session HLS en reconstruction annonce
   sa cible des secondes avant d'y être, mpv annonce la cible puis la position de sa première image,
   un `<video>` se recale sur son image clé, et des positions d'avant le saut peuvent suivre
   l'annonce. L'horloge qui défile est le seul signe d'une image que tous les moteurs partagent.
6. **Tout ce qui interrompt rend l'image et le son aussitôt**, en fondu court : souris sur la pastille
   (le compte repart de zéro, et le fondu avec lui), touche ou doigt qui gèle, réglage coupé, pause,
   recherche, doigt sur la barre, petite fenêtre, panne, saut refusé, saut perdu (la lecture joue
   encore le passage 3 s après). Une interruption vaut pour tout le compte à rebours en cours. L'épisode
   suivant, la sortie et l'arrière-plan rendent tout d'un coup : rien n'y garantit une minuterie.
7. **Une garde de temps rend tout quoi qu'il arrive** : une seconde après l'heure du saut s'il n'est
   pas parti, 6 s après son départ s'il n'a pas atterri.
8. **La pastille pressée éteint l'image en 200 ms, puis le saut part** (`beginSkip` répond quand le
   noir est à l'écran). Dès la pression, la pastille se range. Une recherche, une pause ou une sortie
   pendant ces 200 ms annule le saut ; l'arrière-plan, où personne ne regarde, le laisse partir aussitôt.
   Déjà noire, l'image n'attend pas.
9. **« Réduire les animations » coupe tout** : pas de fondu, on passe de la vraie image à la vraie
   image. Le mode léger garde le fondu, qui ne redessine qu'un aplat.
10. **Un réglage coupé pendant le compte à rebours l'arrête**, au lieu de ne valoir que pour le
    prochain : il peut changer depuis un autre appareil du compte.
11. **Rien ne se propose derrière le noir d'un saut** (`holdsScreen`). L'intro qui suit un récap
    attend que son image soit là : elle armait son compte à rebours sur la cible annoncée.

### Correction : une image qui n'était pas celle du film

Retour de l'utilisateur, captures à l'appui : au saut, une image floue s'ouvrait en plein cadre, puis
tout sautait vers la vidéo. Trois causes.

- **L'image d'arrivée** (`SkipIntroArrival`, `onyx_skip_intro_strip.dart`) : posée sur l'`Overlay`,
  donc au-dessus du voile et de la vidéo, étirée à toute la fenêtre en `BoxFit.cover`. C'est une image
  de la barre de lecture : 480 pixels de large, sans le cadrage du film, et un autre plan que celui où
  la lecture se pose. Son rang est arrondi au plus proche (`TimelinePreviewManifest.indexFor`, un
  intervalle de 4 à 20 s) et le serveur y extrait l'image clé qui **précède** cette seconde
  (`previews.go`, `-skip_frame nokey -noaccurate_seek`). Elle ne peut pas être la bonne, quel que soit
  son cadrage : **elle est retirée**. Elle n'avait pas d'autre usage ; les vignettes de la barre, sous
  le pointeur, restent.
- **Le voile se levait trop tôt** : à la première milliseconde avancée, et 380 ms après le saut, donc
  sous l'arrivée encore en train de s'effacer. Les deux images se superposaient.
- **La pastille restait à l'écran, pleine, sur « 1 »** : le récap sauté annonçait sa cible, dans
  l'intro, et la proposition suivante pouvait naître dans la même image. Même durée, donc un
  remplissage qui ne repartait pas. Il repart maintenant avec le passage. Et un passage sauté, seul ou pressé, ne se
  repropose plus tant que la lecture ne l'a pas quitté pour de bon (`_noteSkippedSegment`).

Le voile devient un `AnimationController` : pressée en plein fondu, la pastille demande le même noir
plus vite, et une animation implicite dont la cible ne change pas garde sa première durée.

Couvert par les tests : le voile est opaque à l'écran quand la recherche part (compte à rebours,
pastille pressée avant et pendant le fondu), il ne se lève que sur une horloge qui défile hors du
passage, aucune image ne sort de la pastille, et aucun autre écran ne montre les images de la barre.

### Écarté

- **Garder l'arrivée, avec le cadrage de la vidéo.** À sa place exacte, ce serait encore un autre plan,
  flou, suivi du même saut.
- **Attendre du moteur qu'il dise sa première image après une recherche.** Aucun signal commun :
  `firstFrames` ne vaut qu'à l'ouverture, et pour AetherEngine seul.
- **Baisser le volume lui-même et le rendre après.** Tout ce qui le lit au mauvais moment (le curseur,
  l'épisode suivant, la coupure du son) aurait retenu le volume éteint.
- **Le filtre de volume de mpv** (`af`) : poser un filtre reconstruit la chaîne audio, et le libmpv
  d'Android a un libavfilter minimal (ADR-0005).
- **Assombrir la vidéo elle-même** (`Opacity`, filtre de couleur) : sans effet sur une surface du
  système.

## Conséquences

- **Où le son ne peut pas s'éteindre**, l'image s'éteint seule et le saut coupe le son comme avant : un
  son envoyé tel quel à un ampli (ExoPlayer, AetherEngine), Safari sur iOS, où le volume d'un élément
  vidéo appartient au système, et sans doute un téléviseur LG (à vérifier : rien ici ne dit si son
  pipeline suit `video.volume`).
- Entre deux fondus, `PlaybackSession.volume` de mpv n'est plus relu du moteur une fois qu'un fondu a
  eu lieu : c'est ce que l'app a demandé qui fait foi, comme sur les trois autres moteurs.
- Un saut qui dépasse 6 s rend une image encore dans l'intro, son compris, sous l'anneau d'attente.
- Une touche ou la télécommande qui presse la pastille gèle d'abord le compte à rebours, puis demande
  le saut dans le même geste : l'image s'éteint en 200 ms depuis là où elle en est.
- Un fondu interrompu ne recommence pas, mais le saut, s'il a lieu, s'éteint quand même en 200 ms.
- `applyMpvNativeOutputTuning` a rejoint `mpv_native_surface.dart` : `mpv_playback_session.dart` était
  à 800 lignes.
- Le noir dure un peu plus : 100 ms de lecture en plus à l'arrivée (un relevé de 250 ms sur ExoPlayer
  et AetherEngine), 250 ms avant le saut quand la pastille est pressée.
- Après une session HLS reconstruite, mpv se dit en tampon jusqu'à deux secondes après avoir repris : le
  voile gris du changement de session (`isSwitchingQuality`) peut encore assombrir l'image quand le
  noir se lève. C'est celui de toute recherche hors de la session, il n'est pas touché ici.
- À vérifier sur l'appareil : la douceur du fondu du son sur chaque moteur (pas de marches), le voile
  au-dessus de la fenêtre mpv de Windows (Dolby Vision) et de la vue Android TV, le noir qui se lève
  sur le film, une session HLS reconstruite, et un téléviseur LG, dont le plan vidéo peut montrer son
  image un peu après que l'horloge a repris.
