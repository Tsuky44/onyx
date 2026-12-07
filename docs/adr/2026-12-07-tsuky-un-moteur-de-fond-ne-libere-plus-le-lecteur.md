# Un moteur Flutter de fond ne libère plus le lecteur Android

- **Statut :** accepté.
- **Date :** 2026-12-07
- **Portée :** `packages/onyx_player_android/.../PlayerHost.kt` (`init`, `attachActivity`,
  `releaseOrphans`).

## Contexte

Sur Android (Galaxy S21, Pixel 9 Pro), le téléphone se mettait en veille pendant la lecture d'un
média, alors que le lecteur pose `FLAG_KEEP_SCREEN_ON` sur la fenêtre de l'activité.

La tâche `workmanager` des alertes « nouveaux épisodes » (`new_episode_alerts.dart`) tourne toutes
les 15 minutes. `workmanager` l'exécute dans un second `FlutterEngine`, créé dans le même processus
que l'interface (`BackgroundWorker.kt`, `FlutterEngine(applicationContext)`), qui enregistre tous
les plugins, dont `onyx_player_android`. Le plugin y construit donc un `PlayerHost`, et le
constructeur de `PlayerHost` appelait `releaseOrphans()`. Cette fonction libérait *tous* les autres
hôtes du processus, y compris celui de l'interface, pourtant bien vivant :

- `activity = null` : le drapeau ne pouvait plus être posé, jusqu'au prochain démarrage de l'app ;
- `sink = null` : plus aucun statut du lecteur ne remontait vers Dart ;
- les `ExoPlayer` en cours étaient libérés : si la tâche passait pendant un film, l'image se
  figeait et le son se coupait.

Reproduit sur l'émulateur : une fois la tâche passée, une lecture n'a plus `KEEP_SCREEN_ON` sur la
fenêtre.

## Décision

Le rattrapage des lecteurs orphelins ne se fait plus à la construction d'un hôte, mais quand un
hôte se rattache à une activité (`attachActivity` avec une activité non nulle). Seul le moteur de
l'interface reçoit une activité ; un moteur de fond n'en reçoit jamais, et ne peut donc plus rien
libérer.

Un orphelin est un autre hôte qui a encore des lecteurs et une autre activité que celle qui arrive.
Un hôte sans lecteur, comme celui d'un moteur de fond, n'est pas touché : il part avec son moteur
(`onDetachedFromEngine` → `releaseAll`).

## Conséquences

- La tâche de fond peut tourner pendant un film sans toucher au lecteur ni au maintien de l'écran.
- Le cas pour lequel le rattrapage existe (une interface recréée dont l'ancien moteur n'a pas
  prévenu) reste couvert : la nouvelle activité libère les lecteurs de l'ancienne.
- Tout futur moteur de fond (autre plugin de tâches, service) est sans danger pour le lecteur tant
  qu'il ne reçoit pas d'activité.
