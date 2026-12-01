# En pause, l'heure se découpe dans l'image et la barre porte les chapitres

> **Révisé le 2026-12-01**, après le premier essai sur de vrais écrans : voir
> [la révision](#révision-du-2026-12-01--tout-se-pose-sur-limage-affichée) à la fin. L'heure n'est
> plus découpée, et les points 1, 3 et 4 de la décision ne tiennent plus. Puis
> [l'heure a quitté la fiche](#seconde-révision-du-2026-12-01--lheure-a-son-cadre) pour le haut de
> l'image.

- **Statut :** accepté. Maquette « Mix 2 · Horloge + Vous regardez » choisie par l'utilisateur le
  2026-12-01, qui a demandé d'ajouter les chapitres sur la barre du bas. Vérifié par les tests de
  widget et sur des captures rendues par les tests (1280 × 720 et 900 × 560, police Manrope) ;
  **pas encore vu sur un appareil ni sur une vraie image de lecteur**.
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/player/widgets/pause_info_overlay.dart`, `pause_clock_veil.dart`
  (nouveau), `pause_info_content.dart`, `player_screen_pause_info.dart`,
  `widgets/onyx/onyx_chrome_theme.dart`.

## Contexte

L'écran « Vous regardez » d'ADR-0137 posait la fiche sur l'image en pause, sous un voile dense à
gauche. Lisible, mais sans caractère : une fiche de plus par-dessus une image. Les maquettes de
veille du 2026-12-01 ont cherché une image plus forte, et l'utilisateur a retenu celle où l'heure
qu'il est, en très grands chiffres, sert de fenêtre sur l'image.

## Décision

1. **Un voile presque opaque, et l'heure découpée dedans** (`PauseClockVeil`). Le voile
   (`pauseInfoVeil`, noir à 93 %) ne laisse de l'image qu'un fantôme ; les chiffres y sont peints en
   `dstOut` dans un calque, et l'image du lecteur paraît nette à travers eux. Rien n'est chargé :
   c'est l'image en pause elle-même, dessous.
2. **L'heure bat à la minute, et seulement à l'image.** `PauseInfoOverlay` arme un réveil à la
   minute suivante tant qu'il est visible ; monté mais invisible, il n'en tient aucun. L'horloge est
   injectable (`clock`) pour les tests.
3. **La fiche passe sous les chiffres.** Pour un épisode : série · saison · épisode en surtitre, puis
   le titre, la ligne de dates et de genres, le résumé. Pour un film : son logo, puis accroche,
   résumé, réalisation et distribution comme avant. « En pause », la date et « Fin vers » montent
   en haut à droite.
4. **L'épisode suivant est une carte couchée à droite de la fiche** (image 16:9 à gauche du texte).
   Dans une fenêtre où elle ne laisserait pas 360 de colonne à la fiche, elle s'efface.
5. **La barre du temps prend toute la largeur et se coupe à chaque chapitre**
   (`PauseInfoContent.chapterMarks`, les mêmes repères que la barre du lecteur). Un repère trop
   près d'un bord ou de son voisin ne coupe rien. Sans chapitre, un seul trait.

Contredit l'ADR-0137 sur son point 7 (« un voile plat, dense à gauche, qui laisse la droite de
l'image visible ») : l'image ne se voit plus que dans les chiffres. Le reste d'ADR-0137 tient : cinq
secondes de calme, aucun geste pris, pas sur un téléphone, rien demandé au serveur.

### Écarté

- **L'image de l'épisode chargée et découpée** (comme la maquette, qui la fait défiler) : une
  requête de plus, et une image qui ne serait pas celle où l'on s'est arrêté.
- **Un défilement lent des chiffres** contre le marquage des écrans OLED : l'heure change déjà
  chaque minute, et une animation sans fin tiendrait le moteur de rendu éveillé pendant toute une
  pause.
- **La dernière réplique en citation** (maquettes Mix 1 et 3) : elle demande une piste de
  sous-titres, absente d'une bonne part de la bibliothèque.

## Conséquences

- Le calque (`saveLayer`) couvre l'écran tant que la pause dure à l'image. Il ne se repeint qu'à la
  minute. À vérifier sur un téléviseur d'entrée de gamme et en mode léger.
- Sur le web, la vidéo est une vue de la plateforme : à vérifier qu'elle paraît bien dans les
  chiffres.
- Les voiles `pauseInfoSideScrim` et `pauseInfoBottomScrim` disparaissent d'`OnyxChromeTheme`.
- Le surtitre « Vous regardez » ne s’affiche plus sur cet écran ; la chaîne reste, le calendrier
  s’en sert.

## Révision du 2026-12-01 : tout se pose sur l'image affichée

- **Statut :** accepté. Géométrie vérifiée par calcul sur 22 tailles d'écran, quatre formats de film
  et les trois modes d'affichage, et regardée sur une maquette rendue d'après elle ; **pas encore vue
  dans l'app ni sur un appareil**.
- **Portée :** `pause_info_layout.dart`, `pause_info_veil.dart`, `pause_clock.dart`,
  `pause_info_sheet.dart`, `pause_info_footer.dart` (nouveaux), `pause_info_overlay.dart`,
  `pause_info_content.dart` (`markName`), `player_screen_pause_info.dart`,
  `native_video_framing.dart` (`pictureRect`), `playback_engine_mpv.dart`
  (`engineFramesActiveArea`, `engineVideoFit`). `pause_clock_veil.dart` disparaît.

### Ce qui n'allait pas

Essayé sur un écran 21:9 et sur un 5:4. Tout se posait sur la **fenêtre**, en points fixes : sur le
21:9 la fiche se tassait en haut et le bas de l'image restait vide ; sur le 5:4 l'heure et « En
pause » tombaient dans la bande noire du haut, et une heure découpée sur du noir est noire. Et le
voile à 93 % cachait l'image. Demandes de l'utilisateur : l'épisode suivant en bas à droite, la
description en bas avec l'heure au-dessus, « sur la page du film et pas dans les bandes noires »,
« En pause » en haut de l'image, un fond plus transparent, le logo de la série et non son nom.

### Décision

1. **Tout se place par rapport au rectangle de l'image affichée** (`NativeVideoFraming.pictureRect`) :
   la vidéo cadrée par le mode d'affichage, sans ses bandes, incrustées comprises, coupée à la
   fenêtre. Un moteur qui cadre le fichier entier (ExoPlayer, AetherEngine, LG) le dit par
   `engineFramesActiveArea` : la part de l'image y est retrouvée dans le cadre.
2. **La géométrie est une fonction pure** (`PauseInfoLayout.of` : fenêtre, image, blocs que le titre
   possède -> rectangles et échelle), vérifiée sur la matrice des écrans. Les widgets n'y décident de
   rien.
3. **Les places.** En haut à droite de l'image : « En pause », la date, « Fin vers ». En bas à
   gauche, de haut en bas : l'heure, le logo (le nom écrit tant qu'il charge, ou s'il n'y en a pas),
   saison et épisode, titre de l'épisode, dates et genres, résumé. En bas à droite : l'épisode
   suivant, sur le bas du résumé. La barre du temps dessous. La fiche est posée sur le bas : un
   résumé court la fait descendre. Elle ne partage jamais sa colonne avec ce qui est à droite, donc
   rien ne se croise, quelle que soit sa hauteur.
4. **Les tailles suivent l'image** (`scaleFor`), de 0,85 à 2,2. Le seuil se mesure sur 540 de haut :
   un film large sur un téléviseur n'a que 535, et ses bandes ne doivent pas rapetisser le texte.
   La taille du texte du système entre dans cette échelle (jusqu'à 1,3) au lieu de s'appliquer aux
   textes seuls, qui sortiraient de leur place.
5. **Quand l'image est trop petite, les blocs s'effacent dans un ordre dit** : deuxième ligne du
   titre et quatrième du résumé, puis la barre descend dans la bande noire du bas s'il y en a une
   assez haute (c'est le seul bloc qui quitte l'image, jamais quand elle remplit l'écran), puis
   l'accroche et le générique, le résumé, la ligne de dates, la taille de l'heure, la saison, le
   titre, l'heure, et le logo en dernier. La carte de l'épisode suivant et les lignes d'« En pause »
   partent dès que la fiche n'aurait plus 300 de colonne. Avant d'effacer, l'échelle cède jusqu'à un
   dixième.
6. **Le voile est à 60 %** (`pauseInfoVeil`, 62 % mesurés au centre), densifié par trois dégradés
   plats : le coin bas gauche derrière la fiche, le bas, et un peu le haut. Sur une image toute
   blanche, chaque texte garde un contraste d'au moins 4,5 (testé). La carte a son propre fond
   sombre (`glassSurface`). Sans `saveLayer` : le calque plein écran disparaît.
7. **L'heure est pleine, en chiffres gras sur une ligne** : les heures en blanc, les minutes en gris
   (blanc à 60 %), Manrope 800 serrée, sans deux-points, haute d'un cinquième de l'image. Choisi par
   l'utilisateur sur maquettes le 2026-12-01 : la disposition de la maquette « Heure 1 », le style de
   la « Heure 4 » ramené sur une ligne. Son dessin tient dans un seul fichier (`PauseClock` :
   l'heure, la taille). Le gris de la maquette (46 %) est éclairci : il descendait à 2,5 de contraste
   sur une image toute blanche, 60 % garde plus de 3, le seuil d'un texte de cette taille (testé).

### Ce que cela contredit, et pourquoi

- **Le point 1 (l'heure découpée dans un voile presque opaque).** Une découpe n'existe que par
  l'opacité de ce qu'elle troue : le voile éclairci, l'image se voit partout et les chiffres
  disparaîtraient. C'est le voile que l'utilisateur a refusé.
- **Le point 3 (l'heure en haut, la fiche dessous, la série en surtitre écrit).** Un épisode se
  présente maintenant par le logo de sa série, comme un film par le sien et comme ADR-0137 le
  faisait.
- **Le point 4 (la carte en haut, à droite de la fiche).**
- Les points 2 et 5 tiennent : l'heure bat à la minute et seulement à l'image, et la barre porte les
  chapitres. L'écart à ADR-0137 se réduit : l'image se voit de nouveau, partout. Le reste
  d'ADR-0137 tient (cinq secondes, aucun geste pris, pas sur un téléphone, rien demandé au serveur).

### Écarté

- **Ajouter la place de l'image à `PlaybackSession`.** Le moteur est choisi à la compilation : deux
  fonctions à côté d'`engineOpensFiles` disent la même chose sans toucher aux huit doublures de test.
- **Mettre tout l'écran à l'échelle par un `FittedBox`**, comme `TvUiScale`. Les blocs ne grandissent
  pas tous pareil (l'heure suit la hauteur de l'image, les textes l'échelle), et ce qui s'efface se
  calcule aux vraies tailles.

### À vérifier

- Les sous-titres restés affichés au moment de la pause passent sous la fiche : le voile y est le
  plus dense, mais il ne les cache plus.
- Sur un téléviseur LG en mode « Remplir la hauteur », le `<video>` garde l'image entière
  (`engineVideoFit`) : l'écran de pause s'y cale.

## Seconde révision du 2026-12-01 : l'heure a son cadre

- **Statut :** accepté. Géométrie vérifiée par calcul sur 36 720 cas (écrans, formats de film, modes
  d'affichage, contenus, texte agrandi) avec les mesures de la police embarquée ; **pas encore vue
  dans l'app**.
- **Portée :** `pause_clock.dart`, `pause_info_layout.dart`, `pause_info_sheet.dart`,
  `pause_info_overlay.dart`, `pause_clock_test.dart` (nouveau).

### Ce qui n'allait pas

Posée sur la fiche, l'heure était petite, basse, et touchait presque le logo. L'utilisateur a tracé
sur une capture le cadre où il la veut, en haut à gauche de l'image : 2,8 à 39,1 % de la largeur, 5,3
à 41 % de la hauteur. Le reste de l'écran lui plaît, et ne doit pas bouger.

### Décision

1. **L'heure n'est plus un bloc de la fiche.** `PauseInfoLayout.clock` est un rectangle à part,
   ancré en haut à gauche de l'image, que `PauseInfoOverlay` pose lui-même.
2. **Elle remplit le cadre sans en sortir** : contre la marge du texte à gauche (5 %), jusqu'à 39 %
   de la largeur pour l'heure la plus large (« 00 00 »), centrée entre 5,3 et 41 % de la hauteur. Le
   corps vient de l'image et jamais de l'heure affichée : il ne saute pas d'une minute à l'autre. Il
   passe de 216 à 262 sur la capture.
3. **Sa place est celle de l'encre des chiffres**, pas celle de leurs boîtes : le premier chiffre
   touche la marge, quel qu'il soit, et le milieu des chiffres est le milieu du cadre. Le moteur de
   texte partage l'interlettrage des deux côtés de chaque signe, ce que l'ancien calcul ignorait :
   l'heure débordait de la marge de 4 pixels sur la capture. Les mesures de Manrope 800 sont
   comparées à son fichier par un test, et l'encre relue sur l'image dessinée.
4. **Rien d'autre ne bouge.** La hauteur que la fiche laisse à l'heure (`clockRoom`) décide toujours
   des blocs qui s'effacent, au pixel près comme avant, et l'ordre ne change pas.
5. **Quand la place manque**, la fiche qui monte dans le cadre pousse d'abord l'heure vers le haut,
   jusqu'à la marge, puis la rapetisse, et l'efface au même rang qu'avant. Le haut de la fiche se
   compte avec toutes ses lignes : l'heure ne bouge pas selon la longueur d'un résumé.
6. **Le voile ne change pas.** Au pire, sur une image toute blanche, les minutes y gagnent : 3,4 de
   contraste dans le cadre, contre 3,2 au-dessus de la fiche.

Contredit le point 3 de la révision précédente (l'heure en haut de la fiche) et le point 7 sur sa
taille (un cinquième de l'image). Son style n'a pas changé.

### Écarté

- **Un corps propre à chaque heure**, qui remplirait le cadre pour « 11 11 » comme pour « 00 00 » :
  l'heure changerait de taille sous les yeux.
- **Élargir le cadre sur une image 4:3 ou en hauteur.** Il suit la largeur de l'image, comme le
  tracé : l'heure y est un dixième plus petite qu'avant en 4:3, et davantage dans une fenêtre en
  hauteur.
- **Un dégradé de plus derrière l'heure** : le contraste tient sans lui, et l'image s'y verrait
  moins.

### À vérifier

- Sur un téléviseur et sur un écran 21:9, où l'heure grandit le plus avec la largeur de l'image.
