# AirPlay : on choisit l'écran, et le film part aussitôt

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-28. Les tests de l'app sont écrits mais n'ont
  pas tourné sur le poste où ils l'ont été (ni Flutter ni Xcode sous Windows). **Rien n'a été mesuré sur une
  Apple TV ni sur un téléviseur** : la liste de ce qui reste à essayer est en bas.
- **Date :** 2026-12-28
- **Portée :** `packages/onyx_player_apple` (`AirPlayCast.swift`, `AetherPlayer.swift`, `lib/src/airplay.dart`) ;
  dans l'app, `services/cast/cast_preparation.dart` (nouveau), `cast_playback.dart`, `cast_profile.dart`,
  `airplay_receiver.dart`, `widgets/global/cast_sheet.dart`, `cast_launch.dart` (nouveau), `theme/app_icons.dart`.
- **Prolonge** l'ADR 2026-12-08-fytroz-diffusion-cast-et-airplay, dont il change les décisions 7 et 9.

## Contexte

Trois reproches de l'utilisateur : les icônes de « Lire sur… » et de « Diffuser sur… » se confondent ; AirPlay
demande de choisir l'écran, puis de toucher la ligne qui apparaît ; et la diffusion AirPlay est longue à
partir et capricieuse. La lecture du code a donné quatre causes :

- **Deux lecteurs se disputaient l'écran.** Depuis le lecteur du téléphone, choisir une sortie AirPlay la
  donnait aussi à AetherEngine, qui reconstruit alors sa session pour la servir au téléviseur sur le réseau
  local (`handleExternalPlaybackChange`), pendant que notre AVPlayer s'y ouvrait.
- **Rien ne se préparait.** Pistes, ticket, session HLS, playlists et premier segment s'enchaînaient après le
  choix de l'écran, chacun attendant le précédent.
- **Un AVPlayer neuf à chaque ouverture** : la sortie AirPlay appartient au lecteur, et la perdre à chaque saut
  renvoyait le téléviseur à son accueil.
- **Une sortie perdue un instant arrêtait tout.** iOS peut ne plus l'annoncer pendant qu'un flux s'ouvre.

## Décision

1. **La ligne « Choisir un écran AirPlay » ouvre la liste d'Apple, et l'écran choisi lance le film.** iOS ne
   donne cette liste à aucune app et n'a pas d'appel public pour l'ouvrir : `showPicker` touche le bouton que
   contient `AVRoutePickerView`. S'il ne s'y trouve plus un jour, la ligne dit de toucher l'icône, qui reste.
2. **Le temps du choix sert à préparer** (`CastPreparation`). À l'ouverture de la feuille : les pistes et le
   ticket. À l'ouverture de la liste AirPlay : la session HLS, chargée en pause dans l'AVPlayer. Ce qui n'a pas
   servi est fermé avec la feuille. Une session préparée sert si le film n'a pas avancé de plus de 15 secondes.
3. **« Diffuser sur… » tient seul la sortie AirPlay** (`AirPlayCast.claimsRoute`) : de l'ouverture de la liste à
   la fin de la diffusion, le lecteur du téléphone n'y a pas droit. Il se met en pause dès l'écran choisi.
4. **Un seul AVPlayer par diffusion**, dont on remplace le contenu, et le départ anticipé de `FastStart`.
5. **Une sortie disparue a cinq secondes pour revenir** pendant un démarrage, une seconde ensuite.
6. **Un écran qui n'avance pas en 12 secondes reçoit une session que tous lisent** (H.264, SDR, stéréo, 1080p),
   une fois. Un récepteur AirPlay qui refuse un flux ne le dit pas : il reste sur du noir.
7. **L'écran choisi le reste.** Tant qu'une diffusion tourne, Chromecast compris, « Lecture » sur une autre fiche
   part sur ce téléviseur (`playOnCastingTv`), avant l'appareil Onyx piloté s'il y en a un.
8. **Les icônes** : « Diffuser sur… » prend l'écran aux ondes, celui que tout le monde connaît. « Lire sur… »
   prend une télécommande avec ses ondes, choisie par l'utilisateur parmi quatre dessins. Phosphor n'en a pas :
   elle est dessinée à son trait dans une police à nous (`tool/onyx_icons.cjs`).

### Écarté

- **Dessiner nous-mêmes la liste des écrans AirPlay.** On saurait les trouver par Bonjour, mais aucun appel
  public n'envoie la vidéo vers l'un d'eux : la liste montrerait des lignes qui ne font rien.
- **Couper `automaticallyWaitsToMinimizeStalling`** : sur un tampon vide, AVPlayer s'arrête pour de bon.
- **Donner toujours le flux compatible** : une Apple TV 4K y perdrait la 4K, le HDR et le son multicanal.

## Conséquences

- Ouvrir la liste AirPlay démarre un transcodage, même si l'on renonce ; il s'arrête avec la feuille.
- La diffusion peut reprendre jusqu'à 15 secondes avant l'endroit où était le lecteur.
- Le départ dépend toujours du réseau, du serveur et du téléviseur : la préparation cache ce temps derrière le
  choix de l'écran, elle ne le supprime pas.

## À essayer sur de vrais appareils

- toucher la ligne ouvre bien la liste, sur iPhone et sur iPad ;
- le temps entre l'écran choisi et la première image, depuis une fiche et depuis le lecteur, sur une Apple TV et
  sur un téléviseur AirPlay ;
- un saut lointain et un changement de piste sans retour à l'accueil de l'Apple TV ;
- un film 4K HDR sur un téléviseur qui ne lit pas le HDR : le flux compatible prend la suite ;
- un deuxième film lancé depuis sa fiche pendant la diffusion ;
- la feuille fermée sans choisir, puis AirPlay depuis le Centre de contrôle : le lecteur y a de nouveau droit.
