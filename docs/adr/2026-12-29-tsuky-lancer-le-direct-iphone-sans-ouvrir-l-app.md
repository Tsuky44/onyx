# Lancer le direct de l'iPhone sans ouvrir l'app

- **Statut :** accepté, pas encore essayé sur un iPhone
- **Date :** 2026-12-29
- **Portée :** `server/push/live*.go`, `server/notify/center.go`, `relay/src/apns.ts`,
  `packages/onyx_push/ios`, `app/ios/OnyxLive`

## Contexte

Sur Android, la barre d'un téléchargement avance dans sa notification, app fermée. Sur iPhone, l'activité
en direct (écran verrouillé, Dynamic Island) ne partait que si l'app était ouverte pendant le
téléchargement, et sa barre avançait par sauts, à chaque nouvelle du serveur.

L'ADR 2026-12-25-fytroz-notifications-par-groupes avait écarté le lancement à distance (`push-to-start`)
parce que le titre serait passé en clair par le relais et Apple.

## Décision

**Contredit l'ADR 2026-12-25-fytroz-notifications-par-groupes sur ce point**, parce que le titre peut
voyager chiffré : iOS n'appelle aucun code avant d'afficher l'activité, mais l'extension qui la dessine
est la nôtre, et peut déchiffrer à ce moment-là.

1. **Le serveur lance la carte.** L'app lui confie l'adresse de lancement (`live_start`, `PUT /api/me/push`).
   Au premier pourcentage, il envoie au relais l'état en clair et la carte (titre, étapes) en `aes128gcm`,
   pour les clés de l'abonnement. Le relais refuse un lancement dont la carte n'a pas cette forme.
   `OnyxLive` l'ouvre avec le trousseau partagé.
2. **L'app répond sans session.** iOS la réveille sans écran, donc sans moteur Flutter : le natif
   (`LiveActivities.watch`) demande l'adresse de la carte et la donne à `POST /api/push/live`, avec le code
   de 128 bits que portait la carte chiffrée. Le serveur n'en garde que l'empreinte.
3. **Une carte par téléphone et par demande** (`push_live_starts`). Balayée, elle ne revient pas. Elle suit
   les mêmes règles que la notification : groupe, silence, film en cours, appareil coupé.
4. **La carte sonne à la place de la notification.** Apple exige une alerte au lancement ; elle porte un
   texte neutre de l'app. La notification du premier pourcentage arrive alors sans bruit.
5. **Le téléphone anime la barre.** Le relais date chaque état (`at`). Avec le pourcentage et l'heure prévue,
   `LivePace` donne à iOS le trajet entier, et la barre glisse sans message.
6. **Un simple pourcentage part en priorité basse**, qu'Apple ne compte pas. Un changement d'étape, ou un
   palier de 5 %, part en priorité haute.

## Écarté

- **`NSSupportsLiveActivitiesFrequentUpdates`.** Il relève le quota de la priorité haute, dont on n'a plus
  besoin toutes les vingt secondes.
- **Les canaux de diffusion (iOS 18).** L'app n'aurait plus à répondre, mais le relais devrait créer et
  effacer des canaux chez Apple : il ne garde rien aujourd'hui.
- **L'affiche dans la carte chiffrée.** Avec elle, le message dépasse les 4 Ko d'Apple. L'app la pose dans
  le trousseau partagé quand iOS la réveille.

## Conséquences

- Le relais se redéploie avant qu'un serveur à jour ne serve. Avant, il refuse le lancement ; le serveur
  oublie l'adresse et la notification ordinaire dit la même chose.
- Apple ne dit pas si une app fermée de force est réveillée. Sinon, la carte reste à son premier état : elle
  l'annonce au bout d'un quart d'heure, et l'app la reprend à son ouverture.
- Le serveur doit être joignable depuis le réseau où se trouve le téléphone, à l'adresse que l'app connaît.
- `OnyxLive` a désormais des droits (trousseau) : `scripts/ci/embed-ios-entitlements.sh` les inscrit.
- Le déchiffrement, la carte et le trajet de la barre se testent sans Mac
  (`packages/onyx_push/tool/test_ios_core.sh`). Le lancement lui-même demande un iPhone.
