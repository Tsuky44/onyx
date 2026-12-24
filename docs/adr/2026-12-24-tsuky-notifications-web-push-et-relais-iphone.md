# ADR 2026-12-24 (tsuky) : notifications instantanées en Web Push, avec un relais pour l'iPhone seulement

- **Statut :** accepté et codé pour le serveur et Android (demandes seulement), essayé sur
  émulateur, pas encore sur un vrai téléphone. Le relais et l'iPhone restent proposés, non essayés.
- **Date :** 2026-12-24
- **Portée :** le serveur (`webpush/`, `push/`, `handlers/push*.go`), l'app Android
  (`packages/onyx_push`, `app/lib/services/push/`), plus tard l'app iPhone/iPad (avec une extension
  de notification) et un petit service, `relay/`. Téléviseurs, ordinateurs et web ne sont pas
  concernés.
- **Remplace :** [ADR 2026-11-25](2026-11-25-tsuky-notifications-instantanees-par-un-relais-aveugle.md),
  dont il garde les évènements poussés (§5) et le repli sur le sondage, et change le transport.
- **Prolonge :** [ADR-0059](0059-notifications-de-nouveaux-episodes.md) et
  [ADR-0077](0077-notification-des-nouvelles-demandes.md).

## Contexte

L'app interroge ses serveurs : tous les quarts d'heure au mieux sur Android, quand iOS le veut sur
iPhone. On veut du direct, sur n'importe quel serveur auto-hébergé, sans rien faire régler à son
administrateur.

**Ce que fait Home Assistant.** À l'enregistrement, l'app donne à *son* serveur deux valeurs : un
`push_token` et une `push_url`. Le serveur poste chaque notification à cette adresse, un relais tenu
par le projet, qui la passe à Firebase, puis à Google ou Apple. Le relais détient les clés de
l'app ; aucun serveur ne les a. Il est limité à 500 envois par jour et par appareil, et il reçoit le
texte en clair. Un serveur derrière une box marche quand même, car c'est lui qui appelle.

**Ce que l'ADR de novembre n'avait pas vu.** Il prévoyait un relais pour les deux plateformes. Or
les serveurs FCM acceptent directement le Web Push standard (RFC 8030, 8291, 8292), signé par une clé
VAPID que chacun génère. Sur Android, un serveur Onyx peut donc parler à Google **sans relais et sans
projet Firebase**. C'est ce que fait `embedded-fcm-distributor` (UnifiedPush) : il s'enregistre
auprès des services Google avec la seule clé publique du serveur. Apple n'a pas d'équivalent pour une
app native : l'iPhone garde un relais, comme chez Mastodon (`webpush-apn-relay`).

## Décision

### 1. Le serveur ne connaît qu'un protocole : le Web Push

```
Android :  serveur Onyx ──Web Push chiffré──────────────▶ Google (FCM) ──▶ téléphone
iPhone  :  serveur Onyx ──Web Push chiffré──▶ relais ──▶ Apple (APNs) ──▶ téléphone
```

- Au premier abonnement, le serveur génère sa paire de clés VAPID et la garde dans sa base.
- L'app s'abonne avec la clé publique du serveur, puis lui confie une adresse d'envoi et une clé de
  chiffrement. Comme la `push_url` de Home Assistant, **c'est l'app qui donne l'adresse**.
- Le serveur chiffre et poste, sans savoir s'il parle à Google ou au relais. Changer de chemin plus
  tard ne demande qu'une mise à jour de l'app, pas celle de tous les serveurs.
- Le contenu est chiffré de bout en bout par le standard. Ni Google, ni Apple, ni le relais ne
  lisent le titre ou le nom du compte.
- La notification contient tout son texte : elle s'affiche même si le serveur n'est pas joignable
  depuis la 4G. Le texte est rédigé dans la langue déclarée par l'appareil (FR/EN). On vise 2,5 Ko
  au plus, car APNs limite à 4 Ko une charge que le base64 gonfle d'un tiers.

### 2. Le relais iPhone ne garde rien

- L'app demande au relais une adresse d'envoi, avec son jeton APNs et la clé publique de son serveur.
  Le relais rend une adresse qui **contient** ces deux valeurs, scellées par une clé qu'il est seul à
  avoir. Il n'a donc pas de base de données.
- À chaque envoi, il vérifie la signature VAPID contre la clé scellée. Une adresse volée ne sert à
  rien à un autre serveur.
- Il limite le débit par adresse et répond `410` quand Apple dit que l'appareil n'existe plus.
- Il voit l'adresse IP du serveur, l'heure et la taille des envois. L'administrateur en est informé
  dans ses réglages et peut couper les notifications instantanées.
- Un binaire Go en image Docker, ou un Worker Cloudflare (voir « Questions ouvertes »). APNs est
  gratuit.

### 3. Serveur

- Table `push_subscriptions` : session, adresse, clés, langue, types acceptés. Une ligne part avec
  sa session, avec son compte, et sur `404`, `410` ou `403` (abonnement pris pour une autre clé).
- `GET`, `PUT` et `DELETE /api/me/push`, et la capacité `push` dans `/api/ping`. Sans elle, l'app
  garde le sondage. `PUSH_NOTIFICATIONS=off` coupe tout, pour un serveur qui ne doit pas appeler
  Google.
- **Adresses acceptées : `fcm.googleapis.com` et le relais.** L'adresse vient d'un utilisateur ; sans
  cette liste, il ferait appeler au serveur n'importe quelle machine du réseau local.
- **Une nouvelle demande se lit dans le flux du compagnon** (celui de l'ADR-0077), que le serveur
  relève chaque minute pour les administrateurs abonnés, et trois secondes après une demande faite
  par Onyx ou un évènement de MediaHub. Ce n'est pas l'évènement qui l'annonce : le flux existe aussi
  chez Overseerr et Jellyseerr, contient les demandes faites sur le site du compagnon, et porte les
  numéros que l'app connaît. Le sondage saute ainsi ce qui a déjà été annoncé.
- **Le sort d'une demande** (acceptée, refusée avec son motif, disponible) vient de
  `request.status_changed`, donc de MediaHub seul. Le demandeur est retrouvé par son nom. Les saisons
  qui changent ensemble font un seul message.

### 4. Apps

- **Android :** un module à nous, `packages/onyx_push`, sur les bibliothèques natives
  `org.unifiedpush.android:connector` et `embedded-fcm-distributor`, une instance par compte. Il
  déchiffre et **affiche le message en Kotlin, sans démarrer Flutter**, dans les canaux de l'app.
  L'app n'intervient que pour s'abonner, au lancement et quand un compte, un réglage ou la langue
  change.
- L'essai avait pris le paquet Flutter `unifiedpush_android`. Il est écarté : il ne relance un moteur
  que si aucun n'a jamais existé dans le processus. Or notre tâche de fond en lance un tous les quarts
  d'heure ; ensuite, un message attendrait l'ouverture de l'app, puis serait rejoué avec les vingt
  derniers.
- Un distributeur UnifiedPush installé à côté (ntfy) n'est pas utilisé : le serveur n'accepterait pas
  son adresse.
- **iPhone/iPad (Fytroz) :** droit `aps-environment`, et une extension de notification en Swift qui
  déchiffre avec CryptoKit avant l'affichage.

### 5. Le sondage reste le filet

Relais en panne, Android sans services Google, serveur ancien, réglage coupé : on retombe sur les
ADR-0059 et 0077.

## Essai Android (2026-12-24)

App jetable en release, sans `google-services.json`, sur émulateur Pixel (image Android 37 avec Play
Store). Envoi depuis un programme Go qui n'utilise que la bibliothèque standard.

| Cas | Résultat |
|---|---|
| Abonnement avec la seule clé VAPID | Adresse `fcm.googleapis.com` obtenue |
| App ouverte | Reçue, déchiffrée, affichée |
| App tuée, écran allumé | Reçue en 0,3 s environ |
| App tuée, écran éteint, Doze profond forcé | Reçue en 0,3 s environ |
| Deux serveurs, deux clés, app tuée | Deux adresses distinctes, les deux reçues |
| Envoi signé par un autre serveur | Refusé par Google (`403`) |
| Texte de 3 900 octets, puis 4 200 | Accepté par Google, puis refusé (`400`, limite de 4 096) |
| App arrêtée de force dans les réglages | Rien, même à la réouverture : le sondage rattrape |

Pas couvert : un vrai téléphone, les marques qui tuent les apps en fond (Xiaomi, Samsung, Huawei) et
une veille de plusieurs heures.

### Dans Onyx

Essai de bout en bout le même jour : le vrai serveur, un faux MediaHub, l'app en debug sur un émulateur
(Android 17), app fermée.

| Cas | Résultat |
| --- | --- |
| Nouvelle demande, avec l'évènement de MediaHub | reçue en 6 s, dont 3 d'attente des autres saisons |
| Nouvelle demande, par le seul relevé du flux | reçue dans la minute |
| Acceptée (deux saisons), refusée, disponible | trois notifications, en 2 à 3 s |
| Réouverture de l'app | la demande manquée est rattrapée, les autres ne sont pas redites |
| « Nouvelles demandes » coupé | seules « Mes demandes » arrivent |
| Passage en français | les messages suivants sont en français |
| Déconnexion | plus d'abonnement, ni sur le serveur ni sur l'appareil |

Non essayé : un vrai téléphone, un build release, deux serveurs à la fois dans Onyx.

## Limites à connaître

- **L'IPA de sideloading n'aura pas le direct.** Sideloadly et AltStore la resignent avec le compte
  de l'utilisateur, et un compte Apple gratuit n'a pas droit au push. Seules les versions TestFlight
  et App Store l'auront.
- **L'enregistrement Web Push d'une app Android est peu documenté par Google.** S'il disparaissait,
  le relais pourrait aussi porter Android : l'app donnerait une autre adresse, les serveurs ne
  bougeraient pas.
- **Une demande faite sur le site du compagnon arrive dans la minute**, pas à la seconde : MediaHub
  n'envoie `request.created` que pour la route qu'Onyx appelle, Overseerr et Jellyseerr n'envoient
  rien.
- **Avec Overseerr et Jellyseerr, le demandeur n'apprend pas le sort de sa demande.** Il faudrait
  recevoir leur webhook. L'app ne montre pas l'interrupteur « Mes demandes » dans ce cas.
- Ce qui est demandé pendant que le serveur Onyx est éteint n'est pas poussé : le sondage le trouve.
- Perdre la base du serveur, donc sa clé VAPID, oblige les appareils à se réabonner. L'app compare la
  clé à chaque ouverture.

## Options écartées

- **Relais pour les deux plateformes** (Home Assistant, ADR de novembre) : fait dépendre Android d'un
  service central sans nécessité.
- **Clés Firebase ou APNs chez chaque administrateur** : ce sont celles de l'éditeur de l'app.
- **Connexion permanente app fermée** : interdite par iOS, notification fixe et batterie sur Android.
- **OneSignal, Pushover, ntfy.sh** : un tiers de plus, avec ses tarifs et ses limites.

## Phases

1. **Essai Android :** fait sur émulateur. Reste à le voir sur un vrai téléphone, avec la phase 2.
2. **Serveur et Android :** fait pour les évènements de demande.
3. **Relais et iPhone (Fytroz pour l'app).** L'archive TestFlight est produite sans signature :
   vérifier que le droit de push survit à `scripts/ci/testflight-upload.sh`.
4. **Les autres évènements** de l'ADR de novembre (§5), nouveaux épisodes compris.

## Questions ouvertes

1. **Hébergement du relais.** Il doit rester en ligne pour tous les iPhone, sur un sous-domaine à
   nous pour pouvoir le déplacer sans toucher aux apps. Sans état, il tient dans une offre gratuite :
   - *Cloudflare Workers* : 100 000 requêtes par jour, 10 ms de calcul par requête. À écrire en
     TypeScript et non en Go. APNs exige HTTP/2 : des développeurs disent que ça marche une fois
     déployé, Cloudflare ne le documente pas. C'est à essayer en premier.
   - *Google Cloud Run* : 2 millions de requêtes par mois, avec l'image Docker en Go, mais il faut un
     compte de facturation.
   - *Le serveur de Tsuky* : gratuit, mais une coupure chez lui touche tous les iPhone.
2. **Qui crée la clé APNs (`.p8`)** dans le compte Apple Developer du projet.

## Sources

- Cloudflare Workers, limites : <https://developers.cloudflare.com/workers/platform/limits/>
- Workers et HTTP/2 vers APNs : <https://github.com/cloudflare/workerd/issues/4841>
- Google Cloud, offre gratuite : <https://docs.cloud.google.com/free/docs/free-cloud-features>
- Home Assistant, protocole : <https://developers.home-assistant.io/docs/api/native-app-integration/notifications>
- Home Assistant, code du serveur : <https://github.com/home-assistant/core/blob/dev/homeassistant/components/mobile_app/notify.py>
- Home Assistant, code du relais : <https://github.com/home-assistant/mobile-apps-fcm-push>
- UnifiedPush, Web Push direct vers FCM : <https://unifiedpush.org/news/20250131_push_for_decentralized/>
- `embedded-fcm-distributor` : <https://unifiedpush.org/kdoc/embedded_fcm_distributor/>
- Paquet Flutter : <https://pub.dev/packages/unifiedpush>
- Relais de Mastodon : <https://github.com/mastodon/webpush-apn-relay>
- Compte Apple gratuit et push : <https://developer.apple.com/forums/thread/811929>
