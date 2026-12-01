# L'épisode suivant en plein cadre, et une intro qui attend sous la souris

- **Statut :** accepté. Proposition A des maquettes « Épisode suivant » (fondu cinéma) choisie par
  l'utilisateur le 2026-12-01, avec un délai allongé de 8 s et un compte à rebours de l'intro qui
  attend sous la souris. La disposition de la page est **remplacée le même jour par la proposition C
  (« face à face »)**, et ses tailles plafonnées au dernier complément ; le délai, l'intro et la vignette restent. Vérifié par
  les tests de widget et du contrôleur ; **pas encore vu sur un appareil**.
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/player/widgets/next_episode_page.dart`, `next_episode_layout.dart`,
  `next_episode_sizes.dart`,
  `player_video_stage.dart`, `video_thumbnail.dart`, `playback/visible_part.dart`,
  `playback/mpv_native_surface.dart`, `playback/mpv_window_host_io.dart`,
  `widgets/onyx/onyx_capsule_button.dart`, `onyx_skip_intro_button.dart`, `onyx_controls_layer.dart`,
  `onyx_pointer_chrome.dart`, `onyx_handheld_chrome.dart`, `onyx_controls_rows.dart`,
  `onyx_chrome_theme.dart`, `hooks/use_episode_navigation.dart`, `player_screen_chrome.dart`,
  `player_screen_pause_info.dart`, `app/lib/theme/app_type.dart`.

## Contexte

La page de l'épisode suivant d'ADR-0130 rangeait le générique en haut à gauche, sur 39 % de
l'écran, à côté d'une image de 420 px de l'épisode qui vient : deux images de même poids, aucune
hiérarchie, et la moitié basse de l'écran vide. L'anneau du compte à rebours était un objet de plus
à côté de « Lire », le résumé de l'épisode manquait, et sur un téléphone la page était réduite d'un
bloc (`FittedBox`), texte compris. Les 5 s du délai ne laissaient pas le temps de lire ni d'atteindre
« Plus tard ».

Côté intro, tout geste gelait le compte à rebours pour de bon, mouvement de souris compris : aller
survoler la pastille « Passer l'intro » suffisait à l'arrêter avant d'y arriver.

## Décision

1. **L'épisode qui vient occupe l'écran.** Son image (`heroBackgroundUrl`) passe en plein cadre sous
   deux voiles plats (`nextEpisodeSideScrim`, `nextEpisodeBottomScrim`). Le titre, la ligne
   série · code · durée, le résumé (`media.overview`) et les boutons se lisent en bas à gauche.
2. **Le générique se range en vignette en haut à droite**, à 64 du bord et 56 du haut sur 1280. Le
   fond de la page est découpé à sa place (`NextEpisodeLayout.videoFrame`), et le nom de l'épisode
   qui finit est écrit à son pied. Un tap sur la vignette veut toujours dire « plus tard ». Sa forme
   et sa taille sont au complément « La vignette » ci-dessous.
3. **« Lire » porte le compte à rebours** : un anneau autour du triangle et « Lire dans N s ». Gelé
   ou sans compte à rebours (minuterie de veille), l'anneau se vide et le bouton dit « Lire ».
   `OnyxCapsuleButton.leadingBuilder` lui donne l'encre du bouton, qui change avec le focus.
4. **13 s au lieu de 5** avant l'épisode suivant (`nextEpisodeCountdownSeconds`). L'intro garde
   ses 5 s : en attendre 13 reviendrait à la regarder.
5. **Un téléphone couché recompose la page** (hauteur sous 480) : mêmes blocs, des tailles de texte
   plus petites et des marges serrées, au lieu d'une réduction d'un bloc.
6. **Sous la souris, l'intro attend ; dehors, elle repart de zéro.** `holdIntroAutoSkip` arrête le
   compte à rebours quand le pointeur entre sur la pastille et le relance du début quand il en sort.
   Un mouvement de souris (`onUserActivity(pointer: true)`) ne gèle plus l'intro. Une touche, la
   télécommande ou un doigt la gèlent toujours, et un mouvement de souris gèle toujours l'épisode
   suivant.

Contredit l'ADR-0130 sur la place de l'image rangée (en haut à gauche, 39 %) et sur l'anneau posé
à côté de « Lire », parce que la maquette retenue fait de l'épisode qui vient le seul sujet de la
page.

### Écarté

- **B, la bande des épisodes de la saison** : la page ne reçoit pas la liste de la saison, et il
  aurait fallu la demander au serveur à chaque générique.
- **C, la carte en coin sur le générique plein écran** : plus discrète, mais elle ne montre ni
  l'image ni le résumé de l'épisode qui vient.

## Conséquences

- La page dépend de l'image de l'épisode : sans elle, le fond reste charbon (`OnyxChromeTheme.stage`).
- Le compte à rebours de l'intro ne s'affiche que si « Passer l’intro automatiquement » (ou son
  pendant pour le récap) est activé dans les réglages de lecture, comme avant.
- À vérifier sur l'appareil : le découpage du fond pendant les 320 ms où l'image rétrécit (la page
  arrive en fondu par-dessus), et la lisibilité du titre sur une image claire.

## Complément (2026-12-01) : la vignette, en 16:9 et remplie

Retour d'essai dans une fenêtre 5:4 : la vignette était presque carrée, et l'image y avait ses bandes
noires en haut et en bas. `PlayerVideoStage` mettait à l'échelle l'écran entier (0,26 dans les deux
sens), donc la vignette prenait la forme de la fenêtre et rangeait les bandes avec l'image.

1. **Toujours 16:9, un tiers de la largeur.** `NextEpisodeLayout` (pur, testé sur toutes les formes
   d'écran) donne la place de la vignette, dont la taille ne dépend pas de l'épisode. La page, l'image
   et le tap lisent cette même place. (Sa place et sa règle de taille : complément « face à face ».)
2. **L'image remplit la vignette par mise à l'échelle et découpage** (`VideoThumbnail`). Le facteur
   est celui qui fait couvrir la vignette par la part de l'écran que l'image occupe vraiment, calculée
   du mode d'affichage, du rapport de l'image et des bandes mesurées dans le fichier. Le moteur ne
   reçoit ni taille ni cadrage : rien n'est enregistré, la sortie rend l'image comme elle était, et le
   trajet (320 ms) part de l'écran tel quel.
3. **Les bandes incrustées dans le fichier sortent aussi quand le serveur les a mesurées**
   (`active_area`, `server/streaming/active_area.go`), y compris chez les moteurs qui ne les retirent
   pas en plein écran. Aucune détection n'est ajoutée dans l'app : un fichier pas encore mesuré garde
   les siennes dans la vignette.
4. **La fenêtre de mpv sous Windows (Dolby Vision profil 5, ADR-0061)** gardait la taille de l'écran :
   `MpvWindowHost` lisait la taille de mise en page, qu'une mise à l'échelle ne change pas, et la
   vignette montrait le coin de l'image. Elle couvre maintenant la part visible de la surface
   (`visiblePartOf`) et `MpvFraming` y garde l'image à sa place (`window`). En plein écran rien ne
   change : la part visible est la surface.
5. **Pas de vignette dans l'image dans l'image** : la page n'y est pas dessinée, et l'image s'y
   rangeait quand même dans un coin de la petite fenêtre.

### Ce que chaque moteur permet

| Surface | Mise à l'échelle et découpage |
|---|---|
| Texture (mpv sous Windows) | peints par Flutter : exacts à chaque image du trajet |
| Fenêtre mpv (Windows, DV profil 5) | suivie toutes les 16 ms, cadrage par options mpv : exact à l'arrivée, un léger retard possible en chemin |
| Vue AppKit ou UIKit (mpv macOS, AetherEngine iOS, tvOS, macOS) | appliqués par Flutter à la vue native ; jamais vus ici sur appareil |
| `SurfaceView` d'ExoPlayer | `PlayerSurfaceFactory.kt` les dit sans effet. C'était déjà le chemin de cette page et des cartes de fin, jamais vérifié sur appareil : **à regarder en premier**. Si l'image ne suit pas, le trou montre le coin du plein écran, et il faudra redimensionner la vue native. Le fond de la page, peint au-dessus, cache de toute façon ce qui dépasse |
| `<video>` (webOS, navigateur) | place et échelle par CSS. Sur webOS, « Remplir la hauteur » est dessiné « Original » : les bandes d'un film large y restent dans ce seul mode |

### Écarté

- **Demander « couvrir » au moteur le temps de la page.** L'image sautait au départ et à l'arrivée,
  chaque moteur le disant à son heure, et la vue se redimensionnait en plein mouvement.
- **Redimensionner la surface à la vignette.** La texture de media_kit se reconstruit à chaque taille,
  et les sous-titres, hors de l'échelle, gardaient leur corps de plein écran.

### Conséquences du complément

- Sous un mode qui rogne déjà, la vignette rogne ce qu'on voyait, pas le fichier : le générique y est
  un peu plus serré.
- Un sous-titre posé dans les bandes noires est coupé avec elles dans la vignette.
- « Réduire les animations » et le mode léger rangent l'image d'un coup, comme tout ce qui est
  géométrique (`AppMotion.move`).
- À vérifier sur l'appareil : ExoPlayer (téléphone et Android TV), webOS, AetherEngine (tvOS
  surtout), mpv sur macOS, et la fenêtre mpv sous Windows avec un film en Dolby Vision profil 5.

## Complément (2026-12-01) : « face à face », la proposition C

Validée par l'utilisateur sur maquettes (16:9 à 1280 × 720, 5:4 à 1200 × 970). L'image en plein cadre
laissait le titre, le résumé et des boutons ordinaires serrés dans un coin, au-dessous d'une image que
le voile assombrissait : la page était grande et presque rien n'y servait.

Remplace les points 1, 2, 3 et 5 de la décision : l'image en plein cadre et ses deux voiles, la
vignette en haut à droite, l'anneau dans « Lire », la recomposition du téléphone couché. Restent le
délai de 13 s, « Plus tard » par la vignette, et l'intro sous la souris.

1. **Deux images 16:9 face à face, sur un fond uni** (`OnyxChromeTheme.nextEpisodeStage`). À gauche
   l'épisode qui finit, en lecture dans sa vignette ; à droite l'image de celui qui vient, plus grande,
   avec le disque de lecture et l'anneau du compte à rebours. La toucher lance l'épisode.
2. **Deux formats** (`NextEpisodeLayout`). Large, en 16:9 et plus : la vignette et le texte à gauche,
   la grande image et les boutons à droite. Haut, en 5:4 et 4:3 : les deux images en haut, alignées
   par le bas, puis le texte et les boutons sur toute la largeur. Entre 1,5 et 1,7 (3:2, 16:10), le
   format large tant que sa colonne porte le titre sur deux lignes et deux lignes de résumé.
3. **Les cotes sont celles des maquettes, à l'échelle de l'écran** : la vignette fait 33 % de la
   largeur dans les deux. Au-delà du 16:9, la hauteur commande : la page garde sa forme, centrée. Les
   boutons font 84 et 88, jamais moins de 48 ; « Lire » prend deux tiers, « Plus tard » un tiers
   (`OnyxCapsuleButton.height`, sans changer les autres).
4. **Le texte tient dans sa place** (`NextEpisodeTextFit`) : le titre sur deux lignes au plus, puis
   réduit jusqu'à 68 %, puis coupé ; le résumé coupé à ce qui reste. Sur un téléphone couché, le
   résumé s'efface avant que le titre ne rapetisse.
5. **Le logo et Retour sont à la place et à la taille du lecteur** (`OnyxChromeMetrics`), le nom de la
   série là où le logo manque, sans requête de plus. Sur un téléviseur, plus de bouton Retour : le
   chrome n'en a pas, et il tombait sur le logo.
6. **Le fond reste percé à la place de la vignette**, peint d'un trait (`_StagePainter`) au lieu d'être
   découpé : sur les surfaces natives, la vidéo est sous la page.
7. **L'image n'est ni une cible de la télécommande, ni un second bouton pour un lecteur d'écran** :
   « Lire » dit déjà la même chose. Sans image d'épisode, le serveur donne l'affiche de la série (2:3),
   recadrée en couvrant, calée sur le haut.

`nextEpisodeSideScrim`, `nextEpisodeBottomScrim`, `OnyxCapsuleButton.leadingBuilder` et
`AppType.stageTitle` n'ont plus d'usage et sont retirés.

### Conséquences de « face à face »

- Les tailles de texte de la page sont calculées depuis l'écran, hors de l'échelle `AppType`, qui n'en
  donne que les planchers.
- En 32:9, la page n'occupe que la moitié de la largeur : c'est le prix d'une image qui laisse leur
  place aux boutons.
- Une fenêtre ou une tablette plus haute que large garde le format haut, avec un vide entre les images
  et le texte. Le lecteur y est rarement : un écran tenu en main est verrouillé couché.
- À vérifier sur l'appareil : le disque et l'anneau sur une image claire, la page sur un téléphone à
  encoche, et le D-pad sur les deux boutons.

## Complément (2026-12-01) : les images suivent la fenêtre, les textes ont un plafond

Retour d'essai à 1918 × 1550 : un titre de 115, des boutons de 141 de haut et 1714 de large à eux
deux, et le logo de la série à 38, perdu en haut. Deux règles se contredisaient. Toute la page était
la maquette agrandie d'un facteur (1,6 ici), sans plafond, textes et boutons compris, et le format
haut partait de tailles déjà plus fortes que le large (titre 72 contre 50). Le logo, lui, gardait la
taille fixe du lecteur : plus la fenêtre grandissait, plus l'écart se creusait.

Remplace les points 3 et 5 de « face à face » pour ce qui se lit et se presse. Les deux formats et
la place des blocs ne changent pas, ni la taille des deux images, sauf au format haut là où le texte
les rétrécissait : elles y reprennent leur taille (iPad 13 pouces : image 730 → 763, vignette
492 → 460).

1. **Deux échelles** (`NextEpisodeSizes`). Les images et les marges suivent la fenêtre
   (`NextEpisodeLayout.scale`). Les textes, les boutons, le disque et le logo suivent l'échelle de
   lecture : la même jusqu'à la taille de la maquette, puis trois fois moins vite, jamais plus de
   1,5. Un téléviseur, mis en page sur 1280, est toujours à 1.
2. **Les mêmes tailles dans les deux formats**, titre excepté (50 au large, 58 au haut, qui a toute la
   largeur) : boutons 60, libellés 20 et 18, surtitre 15, résumé 18, une ligne de résumé de 46 corps
   au plus.
3. **Au format haut, la page est un seul bloc au milieu de la hauteur.** Le texte était calé en bas
   avec ses boutons, loin des images. « Lire » a la largeur de la vignette et « Plus tard » commence
   sous l'image. Au format large, ils gardent ensemble la largeur de l'image.
4. **Au format large, les images gardent la place que la maquette comptait aux boutons** (84), même
   s'ils sont plus petits : en 21:9 l'image y aurait grandi, et la page perdu sa forme.
5. **Le logo a sa taille à lui** : 64 dans une fenêtre de 720, à l'échelle de lecture du petit côté,
   jamais moins de 40 ni du logo du lecteur agrandi d'un cinquième (72 sur un téléviseur). Retour est
   à sa mi-hauteur, au même bord qu'avant. Un logo tout en longueur s'arrête à cinq fois sa hauteur ;
   le nom de la série qui le remplace suit sa taille.

| Fenêtre | Titre | Résumé | Boutons (haut ; Lire + Plus tard) | Logo |
|---|---|---|---|---|
| 1918 × 1550 | 115 → 70 | 30 → 22 | 141 ; 1142 + 571 → 72 ; 639 + 320 | 38 → 89 |
| 1280 × 720 | 50 → 50 | 17 → 18 | 84 → 60 ; 461 + 231 | 38 → 64 |
| 1920 × 1080 | 75 → 58 | 26 → 21 | 126 → 70 ; 692 + 346 | 38 → 75 |
| 2560 × 1080 | 75 → 58 | 26 → 21 | 126 → 70 ; 773 + 387 | 38 → 75 |
| 1024 × 768 | 57 → 46 | 15 → 14 | 70 ; 615 + 308 → 48 ; 344 + 172 | 38 → 65 |
| 800 × 600 | 45 → 36 | 13 → 13 | 54 ; 481 + 240 → 48 ; 269 + 135 | 38 → 53 |
| 640 × 360 | 25 → 25 | 13 → 13 | 48 → 48 ; 231 + 115 | 28 → 40 |
| Téléviseur | 50 → 50 | 17 → 18 | 84 → 60 ; 461 + 231 | 60 → 72 |

### Écarté

- **Baisser les cotes de la maquette et garder une seule échelle** : la page aurait été juste à une
  taille de fenêtre et trop grosse ou trop petite aux autres.
- **Un plafond net, sans pente** : à 2560 × 1440, un titre de la taille de celui de 1280 × 720 sous
  une image deux fois plus grande se lit comme une légende.
- **Grandir le logo autour de la flèche restée à sa place** : il touchait le haut de la fenêtre.

### Conséquences de ce complément

- La flèche de Retour est plus basse que dans le chrome (22 points à 1918 × 1550, 26 au plus) : elle
  suit le milieu du logo. Les deux ne sont jamais affichés ensemble.
- Le vide entre les images et le texte, noté à « face à face » pour les fenêtres hautes, a disparu.
- Vérifié par une simulation des mesures et un rendu HTML dans la police de l'app ; **pas vu dans
  l'app**, qui ne se compile pas sur cette machine.
