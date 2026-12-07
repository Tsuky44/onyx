# Une image figée sous une horloge qui avance se rattrape, et la séance cesse de l'attendre en boucle

- **Statut :** accepté. Signalé par l'utilisateur après une séance « Regarder ensemble »
  (2026-12-06) : invitée sur le même Galaxy S21 (SM-G991N, Onyx 1.2.15), même contenu Dolby
  Vision + E-AC3 en Direct Play que le 2026-11-29. Image fixe, pas de son, **mais la barre de
  progression avance** ; s'y déplacer ne relance rien. L'hôte voit « En attente d'Attala ».
  Couvert par des tests ; **pas encore revu en séance réelle**. Ce qui fige ExoPlayer n'est
  toujours pas établi.
- **Date :** 2026-12-07
- **Portée :** `PlayerHost.kt` (plugin `onyx_player_android`), `playback/playback_session.dart`
  (`PlaybackDiagnostics.liveFrameCount`), `playback/exo_playback_session.dart`,
  `playback/frozen_clock.dart`, `playback/playback_rescue.dart`, `playback/live_frame_probe.dart`
  (nouveau), `playback/stall_trace.dart` (nouveau), `hooks/player_controller_rescue.dart`,
  `hooks/use_player_watch_party.dart`, `services/watch_party.dart`, `services/client_log.dart`,
  et leurs tests.
- **Prolonge** l'[ADR du 2026-11-30](2026-11-30-tsuky-lecture-figee-sans-tampon-et-seance-qui-previent.md).

## Contexte

La règle du 2026-11-30 (`FrozenClock`) ne voit qu'une position qui ne bouge plus. Ici, la
position avançait : pour l'app, la lecture était saine, et rien ne l'a rouverte. Le journal
de l'invitée (rejoué au relancement, l'envoi ayant échoué à 22:35) ne contient **aucune ligne**
pendant les seize minutes du gel : ni l'état du moteur, ni les pauses imposées par la séance,
ni les chargements signalés. Seule trace : un `Null check operator used on a null value` non
rattrapé à l'ouverture du lecteur, sans dire d'où.

Côté hôte, « En attente d'Attala » revenait sans cesse : le serveur cesse d'attendre au bout
de 20 s (`lagging`), mais chaque nouveau hoquet du téléphone redemandait une attente.

Le compteur d'images d'ExoPlayer remonté jusque-là (`onVideoFrameProcessingOffset`) n'est
publié qu'à l'arrêt du rendu : il ne pouvait rien dire d'une lecture en cours.

## Décision

1. **Le compte d'images rendues est relevé en direct** dans les compteurs du décodeur
   (`videoDecoderCounters.renderedOutputBufferCount`), sous le même champ `renderedFrames` du
   contrat Pigeon. Le cumul à travers une réinitialisation reste fait côté Dart, comme pour les
   images perdues. `PlaybackDiagnostics.liveFrameCount` dit qu'un moteur compte ainsi : seul
   ExoPlayer pour l'instant (mpv rend sous ce nom le nombre d'images du fichier).
2. **`FrozenClock` juge aussi l'image** : une horloge qui avance sans nouvelle image est
   immobile. Un compte absent ou qui recule ré-ancre sans juger. `LiveFrameProbe` ne le lit que
   d'un moteur qui compte en direct, écran vu (en arrière-plan, Android reprend la surface) et
   au-delà de zéro image. Le reste suit l'échelle existante : rouvrir, transcoder, écran d'échec.
   Le journal dit `la position avance mais aucune image ne s'affiche`.
3. **Après un `lagging` qui le concerne, l'appareil ne redemande pas d'attente pendant 60 s** ;
   le chargement en cours n'est plus signalé du tout. Ce n'est pas contredire l'ADR-0029 §4 bis :
   c'est la même règle (« ne pas bloquer tout le monde en boucle ») étendue aux chargements
   suivants.
4. **Le journal dit ce qui manquait** : `StallTrace` écrit, toutes les 10 s où une lecture
   voulue ne défile pas (position < 8 s ou aucune image), la position, les images et l'état du
   moteur ; la séance écrit chaque pause ou relance qu'elle impose (et pourquoi), chaque
   changement de qui est attendu, et la raison d'un chargement signalé ; une erreur non
   rattrapée porte ses trois premiers appels au code d'Onyx.

### Écarté

- **Un garde dans le natif** qui rouvrirait lui-même : la décision reste dans `PlaybackRescue`,
  commune aux moteurs ; le natif ne fait que compter.
- **Écarter le Direct Play Dolby Vision sur Exynos** : sans preuve que c'est lui, ce serait
  retirer le 4K à tous ces téléphones. Le journal du prochain gel dira si l'échelon
  « transcodage » est celui qui rend l'image.
- **Lire le compte de mpv** (`frame-count`, total du fichier) : faux pour cette règle ; à
  corriger à part si les statistiques de mpv doivent compter les images rendues.

## Conséquences

- Une image figée sous une horloge qui avance se rouvre au bout d'environ six secondes, puis
  passe au transcodage si la réouverture ne suffit pas.
- L'hôte attend au plus 20 s un appareil qui décroche, puis 60 s de répit sans nouvelle attente.
- Une ligne au journal toutes les 10 s au plus pendant un gel, rien pendant une lecture saine.
- Épinglé par `frozen_clock_test.dart` (« une image arrêtée sous une horloge qui avance »),
  `playback_rescue_test.dart`, `live_frame_probe_test.dart`, `stall_trace_test.dart`,
  `watch_party_session_test.dart` (« once the party stops waiting for this device… ») et
  `client_log_test.dart`.

## À vérifier

- Sur le Galaxy S21 : qu'une lecture saine en Direct Play 4K ne se dise jamais figée (le
  compte d'images doit monter chaque seconde au premier plan).
- Au prochain gel, lire dans le journal l'état du moteur et l'échelon qui a rendu l'image.
- Piste relevée en parallèle (session « veille Android ») : la tâche workmanager des alertes
  d'épisodes crée un `FlutterEngine` en arrière-plan toutes les 15 min, dont le `PlayerHost`
  libérait à l'init les lecteurs de l'hôte de l'interface (`releaseOrphans()`). Si le journal
  du prochain gel montre un moteur muet à heure fixe, c'est elle, et son correctif suffit.
