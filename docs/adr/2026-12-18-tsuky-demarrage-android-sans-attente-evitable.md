# ADR — Android : ExoPlayer construit pendant le ticket, cache levé à la première image

- **Statut :** accepté, gain non encore mesuré sur appareil
- **Date :** 2026-12-18
- **Portée :** `packages/onyx_player_android` (`pigeons/messages.dart`, fichiers générés,
  `PlayerHost.kt`), `app/lib/screens/player/playback/` (`exo_playback_session.dart`,
  `aether_playback_session.dart`, `first_frame_edge.dart`). Complète
  l'[ADR-0009](0009-lecteur-exoplayer-sur-android.md).

## Contexte

Le démarrage d'une lecture paraissait plus lent sur Android. En suivant le chemin entre le clic et
la première image, deux attentes évitables sont apparues dans le lecteur lui-même :

1. **ExoPlayer était construit à l'ouverture.** `PlayerInstance.ensurePlayer()` ne tournait que
   dans `open()`, donc après le ticket de lecture (un aller-retour au serveur), alors que Dart
   règle les tampons (`applyTuning`) *avant* d'attendre ce ticket. La construction (moteurs de
   rendu, FFmpeg de NextLib) s'ajoutait au temps du ticket au lieu de s'y fondre.
2. **Pas de signal de première image.** `ExoPlaybackSession.firstFrames` était vide : le
   contrôleur levait son cache quand la position avançait, soit au relevé suivant (toutes les
   250 ms) après l'image. AetherEngine, lui, publiait déjà ce signal.

## Décision

1. **`applyTuning` construit le lecteur.** Il le reconstruit si les tampons changent, et le crée
   s'il n'existe pas. `open()` retrouve un lecteur prêt. Le commentaire existant le notait déjà :
   ce point du code est toujours suivi d'une ouverture.
2. **`OnyxPlayerStatus.firstFrameShown`**, porté par `onRenderedFirstFrame`. Il retombe à chaque
   `open()` et `stop()`, pas à chaque saut (ExoPlayer rappelle `onRenderedFirstFrame` après chaque
   remise à zéro du décodeur, et seule l'ouverture intéresse Dart).
3. **`FirstFrameEdge`** publie le front montant de ce drapeau dans `firstFrames`, sur Android
   comme sur Apple (même contrat, une seule implémentation). Un état du média précédent encore en
   route ne passe pas pour une nouvelle image.

## Conséquences

- La ligne `PLAYER STARTUP` gagne une étape `picture` sur Android, et `shown` arrive à l'image
  même. Comparer les lignes avant et après donne le gain réel.
- Le cache se lève sur l'image peinte, lecture lancée ou non : ExoPlayer peint la première image
  dès qu'il est prêt, même en pause. C'est le comportement déjà en place sur Apple.
- Un lecteur construit puis abandonné (écran fermé avant l'ouverture) est libéré par `release()`,
  comme avant.
- La construction reste sur le fil principal, comme avant : elle n'est que déplacée plus tôt.
