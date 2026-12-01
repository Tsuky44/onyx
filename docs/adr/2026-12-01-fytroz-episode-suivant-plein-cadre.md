# L'épisode suivant en plein cadre, et une intro qui attend sous la souris

- **Statut :** accepté. Proposition A des maquettes « Épisode suivant » (fondu cinéma) choisie par
  l'utilisateur le 2026-12-01, avec un délai allongé de 8 s et un compte à rebours de l'intro qui
  attend sous la souris. Vérifié par les tests de widget et du contrôleur ; **pas encore vu sur un
  appareil**.
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/player/widgets/next_episode_page.dart`, `next_episode_layout.dart`,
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

1. **Toujours 16:9, un tiers de la largeur.** `NextEpisodeLayout.videoFrame` (pur, testé sur seize
   formats) donne la place de la vignette : 33 % de la largeur, au plus 42 % de la hauteur, ancrée en
   haut à droite, coins de 16. Elle recule avant de toucher le bloc de texte, mesuré tous blocs pleins
   et à la taille de texte du système : sa taille ne dépend pas de l'épisode. La page, l'image et le
   tap lisent cette même place. L'ancrage, les marges et les parts sont des valeurs de cette classe :
   une autre disposition ne change qu'elles.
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
- Sur une fenêtre de 960 × 540 et sur un téléphone à encoche, le bloc de texte (62 % de la largeur)
  borne la vignette à 25 % et 23 % : seule une autre disposition peut l'agrandir.
- « Réduire les animations » et le mode léger rangent l'image d'un coup, comme tout ce qui est
  géométrique (`AppMotion.move`).
- À vérifier sur l'appareil : ExoPlayer (téléphone et Android TV), webOS, AetherEngine (tvOS
  surtout), mpv sur macOS, et la fenêtre mpv sous Windows avec un film en Dolby Vision profil 5.
