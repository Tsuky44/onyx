# La carte « À l'écoute » sur iPhone et iPad

- **Statut :** accepté, **non compilé** (écrit sous Windows), pas encore vu sur un appareil.
- **Date :** 2026-12-15
- **Portée :** `packages/onyx_player_apple` (contrat Pigeon, `NowPlayingCard.swift`),
  `AetherPlaybackSession`, `PlayerMediaKeysBinding`. iPhone et iPad seulement.
- **Suit** [la montée à AetherEngine 7.83](2026-12-15-tsuky-aetherengine-7-83.md).

## Contexte

Depuis AetherEngine 7.69.1, le son d'une vidéo continue écran verrouillé ou app quittée sur
iPhone et iPad. Personne ne publiait de carte « À l'écoute » : écran éteint, le film jouait sans
aucun moyen de le mettre en pause sans rouvrir l'app. Le Mac a déjà sa carte côté app
(`MacosNowPlaying`) ; l'iPhone n'avait rien.

## Décision

**Le moteur publie la carte, Dart décide de chaque commande.**

- **Le moteur publie** (`ownsVideoNowPlayingSession`, `ownsVideoNowPlayingCommands`,
  `ownsSoftwareNowPlaying`, posés à la création de chaque lecteur iOS) : titre, affiche, position,
  durée et vitesse, sur la route native (`MPNowPlayingSession`) comme sur le décodage logiciel.
  Il enregistre lecture, pause, bascule, sauts de 10 s et la barre de position.
- **Les commandes repartent vers Dart** (`nowPlayingCommandInterceptor` → flux Pigeon
  `remoteCommandReceived`) au lieu d'agir sur le moteur. Toute demande de lecture passe par le
  contrôleur (`PlaybackIntent`, ADR du 2026-11-23) : une pause faite dans son dos ferait mentir le
  bouton, la séance partagée et le rapport au serveur. La carte suit donc les mêmes chemins qu'un
  appui à l'écran (`_togglePlayPause`, `_seekRelative`, `_seekTo`), reprise ailleurs et question
  « Toujours là ? » comprises.
- **« Lecture » et « pause » ne basculent que vers l'autre état**, comme les touches du Mac. Les
  sauts de la carte restent des sauts : ils ne mènent pas à l'épisode suivant comme la touche
  « avance rapide » d'un clavier.
- **Avant de transmettre une lecture**, le natif réactive la session audio, comme le moteur pour
  une commande qu'il traite lui-même : iOS a pu la désactiver pendant la pause.
- **L'identité** (titre du lecteur, affiche de la série ou du film) est posée par l'écran du
  lecteur à son ouverture, d'abord sans image puis avec l'affiche tirée du cache d'images de l'app.
  Le plugin la garde et la repose à chaque ouverture, puisque l'arrêt du moteur l'efface.
- **Un lecteur sans carte posée laisse le moteur répondre seul** (la musique rétro, par exemple).
- **Ni Mac, ni Apple TV.** Le Mac garde sa carte côté app. Sur l'Apple TV, la télécommande passe
  déjà par l'écran du lecteur, et une seconde voie risquerait un double appui.
- Sur iPad, les touches média d'un clavier passent par la carte tant qu'elle est posée :
  `handleKeyboardEvent` ne les traite plus, pour ne pas basculer deux fois.

## Conséquences

- Aucun texte d'interface nouveau : la carte montre le titre et l'affiche du média.
- La carte disparaît à la fermeture du lecteur (`release` arrête le moteur). Au passage d'un
  épisode, chaque écran pose sa carte sur son propre lecteur.
- **À valider sur iPhone :** carte écran verrouillé avec titre et affiche ; pause, lecture, ±10 s
  et barre depuis l'écran verrouillé et le centre de contrôle ; bouton des AirPods ; un film en
  VP9 ou AV1 logiciel (carte du chemin logiciel) ; reprise après une longue pause écran éteint
  (le son doit revenir) ; séance partagée suivie depuis l'écran verrouillé ; image dans l'image
  ouverte en même temps.
