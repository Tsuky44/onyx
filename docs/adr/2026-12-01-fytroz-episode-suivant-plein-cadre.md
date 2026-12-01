# L'épisode suivant en plein cadre, et une intro qui attend sous la souris

- **Statut :** accepté. Proposition A des maquettes « Épisode suivant » (fondu cinéma) choisie par
  l'utilisateur le 2026-12-01, avec un délai allongé de 8 s et un compte à rebours de l'intro qui
  attend sous la souris. Vérifié par les tests de widget et du contrôleur ; **pas encore vu sur un
  appareil**.
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/player/widgets/next_episode_page.dart`, `player_video_stage.dart`,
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
2. **Le générique se range en vignette en haut à droite** : 320 × 180 sur 1280, à 64 du bord et 56
   du haut (`nextEpisodeScale` 0,26). Le fond de la page est découpé à sa place
   (`PlayerVideoStage.visibleFrameFor`), et le nom de l'épisode qui finit est écrit à son pied. Un
   tap sur la vignette veut toujours dire « plus tard ».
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
