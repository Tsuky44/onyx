# L'intro s'éteint avant de se passer

- **Statut :** accepté. Demande de l'utilisateur du 2026-12-01 : au moment du saut automatique,
  l'image et le son ont déjà disparu en fondu, et l'image de la pellicule s'ouvre sur ce noir. Écrit
  sans Flutter sur la machine : **ni compilé, ni joué, ni vu sur un appareil**.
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
   part et se pose en douceur (`AppMotion.revealFade`). Tous deux ont fini 300 ms avant le saut, donc
   100 ms avant que l'arrivée ne s'ouvre (96 % du compte à rebours). Le récap suit la même règle.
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
5. **Le noir et le silence tiennent jusqu'à ce que la lecture ait atterri** : une position sortie du
   passage **et** qui avance (une session HLS en reconstruction annonce sa cible des secondes avant d'y
   être), au moins le temps que l'arrivée couvre l'écran, et 6 s au plus. Ensuite l'image et le son
   reviennent en 260 ms.
6. **Tout ce qui interrompt rend l'image et le son aussitôt**, en fondu court : souris sur la pastille
   (le compte repart de zéro, et le fondu avec lui), touche ou doigt qui gèle, réglage coupé, pause,
   recherche, doigt sur la barre, petite fenêtre, panne, saut refusé, saut perdu (la lecture joue
   encore le passage 3 s après). Une interruption vaut pour tout le compte à rebours en cours. L'épisode
   suivant, la sortie et l'arrière-plan rendent tout d'un coup : rien n'y garantit une minuterie.
7. **Une garde de temps rend tout quoi qu'il arrive** : une seconde après l'heure du saut s'il n'est
   pas parti, 6 s après son départ s'il n'a pas atterri.
8. **La pastille pressée pendant le fondu** le laisse finir jusqu'à l'atterrissage : rendre le son un
   instant avant le saut ferait entendre un éclat d'intro. Pressée avant, le saut coupe comme avant.
9. **« Réduire les animations » coupe tout** : ni fondu ni arrivée. Le mode léger garde le fondu, qui
   ne redessine qu'un aplat, et perd l'arrivée, comme ailleurs (`AppMotion.reduced`).
10. **Un réglage coupé pendant le compte à rebours l'arrête**, au lieu de ne valoir que pour le
    prochain : il peut changer depuis un autre appareil du compte.

### Ce que cela change à l'ADR de la pellicule

- Son point « si le saut met plus d'une seconde à se poser, l'arrivée s'efface sur une image encore
  dans l'intro » : l'arrivée s'efface désormais sur du noir, et c'est le noir qui attend. L'arrivée
  n'est pas tenue plus longtemps : posée sur l'`Overlay`, elle cacherait l'anneau d'attente, les
  commandes et le panneau « Réessayer », que le voile laisse au-dessus de lui.
- Son point 3 (l'arrivée à 96 %) tient. La valeur devient publique
  (`OnyxSkipIntroButton.arrivalAt`) : un test vérifie que le fondu a fini avant elle.
- Sans pellicule, le fondu marche quand même, sur le remplissage de la capsule.

### Écarté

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
- Une touche ou la télécommande qui presse la pastille gèle d'abord le compte à rebours, comme avant :
  l'image et le son reviennent pendant que le saut part.
- `applyMpvNativeOutputTuning` a rejoint `mpv_native_surface.dart` : `mpv_playback_session.dart` était
  à 800 lignes.
- À vérifier sur l'appareil : la douceur du fondu du son sur chaque moteur (pas de marches), le voile
  au-dessus de la fenêtre mpv de Windows (Dolby Vision) et de la vue Android TV, l'enchaînement
  arrivée puis film, une session HLS reconstruite.
