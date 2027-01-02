# 🚀 Onyx — Serveur Média (Back-End Go)

Le serveur d'Onyx : un binaire Go et une base SQLite. Il indexe vos dossiers, sert les fichiers en **Direct Play** (requêtes HTTP Range, `206 Partial Content`) et ne transcode qu'en repli, avec FFmpeg, quand l'appareil ne sait pas lire le fichier.

---

## 🛠 Choix techniques

- **Go sans CGO** : SQLite par le pilote pur Go `modernc.org/sqlite`, en mode WAL (les écritures de progression ne bloquent pas les lectures).
- **Direct Play d'abord** ; le transcodage HLS suit une échelle de débits (ADR-0022), l'encodeur matériel reste facultatif (ADR-0023).
- **Léger** : objectif de moins de 20 Mo de RAM au repos.

---

## 📂 Organisation du code

| Dossier | Rôle |
|---|---|
| `main.go` | Point d'entrée : réglages, routes de l'API, tâches de fond. |
| `handlers/` | HTTP : décoder, autoriser, appeler, encoder. |
| `indexer/` | Parcours des disques, identification, métadonnées, surveillance des dossiers. |
| `libraries/` | Les bibliothèques et les dossiers proposés à leur création. |
| `streaming/` | Sondage ffprobe, plan de lecture, HLS, transcodage, aperçus. |
| `subtitles/`, `playbackauth/`, `streamcache/` | Sous-titres extraits, tickets de lecture, cache de flux. |
| `database/` | Ouverture de la base, PRAGMA, migrations. |
| `models/` | Structures partagées et leur JSON. |
| `mediahub/`, `tmdb/`, `httpx/` | Services externes et les seuls clients HTTP sortants. |
| `codeguard/` | Tests qui relisent tout le serveur pour faire tenir une convention. |
| `Dockerfile`, `docker-entrypoint.sh` | L'image et son démarrage (`PUID`/`PGID`). |

Les décisions d'architecture sont dans [`docs/adr/`](../docs/adr/).

---

## ⚙️ Comment lancer le serveur (Docker Compose)

Le dépôt fournit à la racine un seul `docker-compose.yml`, d'une douzaine de lignes. Il ne contient que ce que Docker doit savoir et n'exige aucun réglage : tout le reste se fait dans l'assistant de l'app.

### 1. Démarrage
```bash
docker compose up -d
```
Pour construire l'image depuis les sources, décommentez `build: ./server` dans `docker-compose.yml`, puis `docker compose up -d --build`.

Le serveur démarre sur le port **8080** et crée la base SQLite dans `./data/player.db`.

### 2. Le compte propriétaire et l'assistant
Ouvrez `http://<votre-serveur>:8080` et créez votre compte : le premier devient le **propriétaire**. L'assistant d'installation guide alors le reste : les bibliothèques (un explorateur parcourt les dossiers de `/media`), la clé TMDB et le service de demandes, chacun avec un test. Ils se changent plus tard dans Paramètres → Serveur ; les anciennes variables `TMDB_API_KEY`, `FANART_API_KEY`, `REQUEST_SERVICE`, `MEDIAHUB_URL` et `MEDIAHUB_API_KEY` sont encore lues, pour qu'une installation existante ne perde rien, mais une installation neuve n'en a pas besoin.

Si vous créez le compte depuis Internet plutôt que depuis la machine ou le réseau local, l'app demande le **code d'installation** que le serveur écrit dans son journal au démarrage : `docker logs onyx-server`.

### 3. Vos médias
Le serveur voit vos médias sous `/media`. Le compose monte `./media`, le dossier à côté de lui : Docker le crée **vide** au premier lancement, donc mettez-y vos médias, ou remplacez `./media` par le chemin du dossier qui les contient, dans le fichier `docker-compose.yml`. Les réglages avancés (`PUID`/`PGID`, `TZ`, les forçages du transcodage `VIDEO_ENCODER` et `MAX_TRANSCODES`, `TLS_CERT_FILE`/`TLS_KEY_FILE`, `TRUSTED_PROXIES`, `LIBRARY_WATCH`, `LIBRARY_POLL_INTERVAL`, `LOG_LEVEL`, `LOG_FORMAT`) se posent dans un bloc `environment:` sous le service ; le transcodage matériel ajoute aussi `devices: ["/dev/dri:/dev/dri"]` : le compose le fournit en commentaire, à décommenter pour un iGPU Intel ou AMD. Les threads d'encodage et le nombre de sessions par défaut suivent les cœurs que le conteneur peut réellement utiliser, donc un `cpus: 4` les réduit en conséquence.

Une bibliothèque se crée depuis l'app, qui propose les sous-dossiers de `/media` (`MEDIA_ROOT` le change, hors de Docker).

Les sous-titres extraits et les aperçus de la barre de lecture sont rangés à côté de la base. Avant toute migration du schéma, la base est copiée à côté d'elle (`player.db.pre-<migration>-<date>.bak`, les trois dernières sont gardées) ; `DB_SKIP_MIGRATION_BACKUP=true` s'en passe quand le disque n'a pas la place. Le conteneur tourne sous root par défaut ; `PUID` (et `PGID`) le font tourner sous un compte sans privilèges, à qui `./data` est rendu au démarrage — les dossiers de médias doivent alors lui être lisibles. Le journal s'écrit en texte sur la sortie d'erreur ; `LOG_FORMAT=json` donne une ligne JSON par entrée, et `LOG_LEVEL` (`debug`, `info`, `warn`, `error`) règle ce qui est écrit.

**Sécurité réseau.**
* `TLS_CERT_FILE` et `TLS_KEY_FILE` font parler le serveur en HTTPS sans proxy inverse. Sans eux, il parle HTTP : mots de passe et jetons circulent en clair hors d'un réseau de confiance, mettez alors un proxy TLS devant.
* `TRUSTED_PROXIES` nomme les proxys dont `X-Forwarded-For` et `X-Forwarded-Proto` sont crus (`172.18.0.2, 10.0.0.0/8`, ou `none`). Par défaut, toute adresse de la machine ou du réseau local l'est : un Caddy ou un Traefik dans le réseau Docker marche sans réglage, mais un client qui se connecte lui-même depuis une adresse privée (Docker Desktop, VPN) peut alors déclarer l'adresse de son choix. Chaque proxy reste borné à dix fois la limite de débit d'un client.
* Tant qu'aucun compte n'existe, le serveur écrit un **code d'installation** dans son journal au démarrage. Créer le compte propriétaire depuis la machine ou le réseau local ne le demande pas ; depuis Internet, l'app le demande dans le champ de l'invitation.
* Les mots de passe choisis (création, demande d'accès, changement, réinitialisation) font au moins 8 caractères. Les comptes créés avant gardent leur mot de passe.

---

## 📡 Documentation de l'API REST

**`GET /api/ping`** (public) dit que le serveur répond, et ce qu'il est : `{"status":"ok","version":"main-abc1234","playback_ticket_version":1,"capabilities":["playback_tickets","progress_long_poll","media_language","watched_by_credits"]}`. Une app lit `capabilities` pour savoir ce que ce serveur sait faire ; la liste est tenue dans `handlers/ping.go`. Les réponses que l'app lit par un modèle ont leur forme de référence dans `contract/` (ADR-0051).

Toutes les routes API (sauf l'inscription/connexion et le stream) requièrent l'en-tête HTTP d'authentification suivant :
`Authorization: Bearer <votre_token_de_session>`

### 🔑 1. Authentification

#### ➡️ Inscription
* **Route :** `POST /api/auth/register`
* **L'inscription libre est fermée.** Elle n'aboutit que dans deux cas : la base n'a encore aucun
  compte (ce premier compte devient le **propriétaire** et reçoit tous les droits), ou un token
  d'invitation valide est fourni.
* Le nom d'utilisateur ne distingue pas la casse : `Mathis` est refusé (`409`) si `mathis` existe
  déjà. La graphie choisie est conservée pour l'affichage.
* **Corps (JSON) :**
  ```json
  {
    "username": "mon_pseudo",
    "password": "mon_super_mot_de_passe",
    "invite_token": "a7f3…"
  }
  ```

#### ➡️ État du serveur
* **Route :** `GET /api/auth/state` — publique, n'expose que deux booléens.
* **Réponse (JSON) :** `{ "setup_required": true, "setup_code_required": false }`. `setup_required` tant qu'aucun compte n'existe ; `setup_code_required` quand, en plus, la requête vient d'ailleurs que de la machine ou du réseau local : l'inscription du propriétaire doit alors porter dans `invite_token` le code d'installation écrit dans le journal du serveur.

#### ➡️ Connexion
* **Route :** `POST /api/auth/login`
* **Corps (JSON) :** `username` + `password`. Le nom d'utilisateur ne distingue pas la casse
  (`MATHIS` ouvre le compte `Mathis`) ; si une ancienne base contient deux comptes qui ne diffèrent
  que par la casse, la graphie exacte l'emporte.
* **Réponse (JSON) :**
  ```json
  {
    "token": "45d17ff25988ba97b819...",
    "user": {
      "id": 1,
      "username": "mon_pseudo",
      "is_owner": true,
      "permissions": { "manage_settings": true, "manage_library": true, "manage_users": true,
                       "delete_media": true, "invite_users": true, "request_media": true },
      "invite_grants": { "request_media": true },
      "otp_enabled": false
    }
  }
  ```
* **Code de vérification (ADR-0041) :** quand le compte a configuré la validation en deux étapes,
  ou que la politique du serveur la lui impose, la connexion répond `401` avec un objet `otp` au
  lieu d'une session :
  ```json
  { "error": "Code de vérification requis…",
    "otp": { "challenge": "9f2c…", "setup": false } }
  ```
  Avec `"setup": true`, l'objet porte aussi `secret` et `uri` (`otpauth://…`) à scanner. La session
  s'obtient ensuite par `POST /api/auth/otp/login`, corps `{ "challenge": "…", "code": "123456" }`
  (le code de l'application ou un code de secours) : même réponse que la connexion, plus
  `recovery_codes` quand le code vient d'être configuré. `401` : code faux ; `410` : étape expirée
  (5 minutes, 5 essais), il faut recommencer la connexion.

#### ➡️ Validation en deux étapes du compte (ADR-0041)
* `GET /api/auth/otp` — `{ "policy", "enabled", "required", "recovery_codes_left" }`.
* `POST /api/auth/otp/setup` — tire un secret : `{ "secret", "uri" }`. `403` si la politique est
  `disabled`, `409` si un code est déjà configuré.
* `POST /api/auth/otp/enable` — `{ "code" }` ; active et rend `{ "recovery_codes": [...] }`.
  `400` : code faux.
* `POST /api/auth/otp/disable` — `{ "password" }`. `403` si la politique l'impose à ce compte.
* `POST /api/auth/otp/recovery-codes` — `{ "password" }` ; remplace les codes de secours.
* La politique est le réglage `otp_policy` de `GET/PUT /api/settings` (`manage_settings`) :
  `disabled`, `optional` (défaut), `admins`, `everyone`. Variable d'environnement de repli :
  `OTP_POLICY`.

#### ➡️ Liaison avec le service de demandes (ADR-0072, ADR-0089, ADR-0136)
* Réglée par `request_service`, `mediahub_url` et `mediahub_api_key` dans `PUT /api/settings`
  (`manage_settings`). `request_service` vaut `mediahub` (défaut), `overseerr` ou `jellyseerr`
  (`400` pour une autre valeur ; variable de repli `REQUEST_SERVICE`). Capacité `request_services`.
* Avec `mediahub`, le compagnon est MediaHub par son API d'intégration v1 (`{url}/api/integrations/player/v1`), ou
  OnyxHub tant qu'il n'est pas retiré. Le serveur reconnaît le dialecte à `GET {url}/api/integrations/player/v1/ping`
  (`200`, `401`/`403` : MediaHub ; `404` : OnyxHub) et le retient 10 minutes.
* Avec `overseerr` ou `jellyseerr`, le serveur parle leur API (`{url}/api/v1`) : `X-Api-Key: <mediahub_api_key>`
  (la clé API de Paramètres → Général), et `X-Api-User: <id>` au nom du compte Seerr qui porte le nom du
  compte Onyx, sinon du compte de la clé (`linked: false`). Les routes `/api/requests/*` rendent les mêmes
  formats ; `releases` rend `501`, `progress` n'a pas d'import, et un refus de Seerr arrive en
  `{ "error" }` français. Les routes `/api/integrations/mediahub/*` et `…/onyxhub/imported` refusent la
  clé (`401`) : Seerr n'appelle pas Onyx. Exemples : `contract/seerr/`.
* Chaque appel porte `Authorization: Bearer <mediahub_api_key>`, et, au nom d'un compte,
  `X-Player-Username` (MediaHub retrouve son compte par ce nom) et `X-Player-Id` (OnyxHub, ADR-0075).
  Formats échangés : `contract/mediahub/` (copie des exemples de MediaHub) et `contract/onyxhub/`.
* `POST /api/settings/mediahub/test` (`manage_settings`) — body facultatif
  `{ "mediahub_url", "mediahub_api_key", "request_service" }` (vides : les valeurs enregistrées). Le
  serveur appelle le ping v1 au nom de l'administrateur, puis, sur `404`, `GET {url}/api/integration/ping`
  d'OnyxHub ; pour Overseerr et Jellyseerr, `GET {url}/api/v1/status` puis le compte de la clé. Il
  rend toujours `200` `{ "ok", "message", "service"?: "onyxhub"|"mediahub"|"overseerr"|"jellyseerr", "version"?, "notes"? }`.
  `notes` : compte de l'administrateur absent du compagnon, `ONYX_WEBHOOK_URL` non réglé (MediaHub).
  Capacité `mediahub_link_test` sur `/api/ping`.
* `POST /api/settings/tmdb/test` (`manage_settings`, ADR-0164) — body facultatif
  `{ "tmdb_api_key" }` (vide : la clé enregistrée ou de l'environnement). Le serveur appelle la route
  `/configuration` de TMDB avec cette clé. Il rend toujours `200`
  `{ "ok", "reason": "ok"|"invalid_key"|"unreachable"|"no_key", "message" }` : `invalid_key` sur un
  `401` de TMDB, `unreachable` quand TMDB ne répond pas (le conteneur n'a peut-être pas Internet),
  `no_key` sans aucune clé. Le message suit la langue de la requête ; la clé n'est jamais renvoyée ni
  journalisée. Contrat : `contract/tmdb_key_test.json`.
* `PUT /api/settings` répond `409` quand il met en place ou change le service de demandes
  (`request_service`, `mediahub_url`, `mediahub_api_key`) sans qu'une clé TMDB existe (celle de la
  requête, celle enregistrée ou `TMDB_API_KEY`) : le catalogue, les fiches et les épisodes des
  demandes viennent de TMDB pour MediaHub, Overseerr et Jellyseerr. Une configuration déjà en place
  n'est jamais bloquée (ADR-0164).
* `GET /api/collection/:id` (numéro TMDB) — une saga : `parts`, ses films dans leur ordre de sortie
  (ceux sans date à la fin), et `extras`, ce que l'assistant a ajouté autour :
  `[{ "name", "titles" }]`. Contrat : `contract/collection.json`.
* `GET /api/collections?query=` (capacité `collections`, ADR
  `2026-12-30-fytroz-la-saga-dans-la-recherche`) — les sagas d'une recherche, 3 au plus :
  `{ "collections": [{ "id", "name", "backdrop_url", "poster_url", "owned", "related" }] }`,
  `owned` comptant ses films que le serveur a. D'abord celles du serveur ; un compte `request_media`
  reçoit ensuite celles qu'il n'a pas, la plus connue d'abord. `related` : le serveur n'en a aucun
  film, mais un titre de ce nom (une série). Vide sous deux lettres.
* `GET /api/requests/catalog?query=&type=&page=` (`request_media`, ADR-0134) — tendances,
  découverte ou recherche TMDB. Une recherche reclasse ensemble les trois premières pages de TMDB
  (correspondance du titre traduit ou original, pondérée par la popularité et les votes), y ajoute
  les titres connus qui commencent par la requête (index tiré de l'export quotidien de TMDB,
  `title-index.db` à côté de la base, ADR-0135) et découpe le tout en pages 1 à 3 sans doublon ; les
  pages suivantes sont celles de TMDB.
* Le catalogue de demandes lit les disponibilités d'une page en un appel (`POST …/availability`,
  `{ "items": [{ "tmdbId", "mediaType" }] }`) ; un OnyxHub ancien qui répond `404`/`405` fait
  retomber sur l'appel par carte, et le lot n'est retenté qu'au bout de 10 minutes.
* `GET /api/requests/media/:id` porte `resendable` (titre et saison) quand le titre est demandé chez
  MediaHub sans que le gestionnaire de téléchargement le suive : la fiche propose de le redemander.
  Ce `pending`-là ne pèse rien face à un fichier de la bibliothèque.
* `POST /api/requests` (`request_media`) — relaie le corps `{ "tmdbId", "mediaType", "title",
  "posterPath", "seasons" }` au nom du compte ; statut et corps de la réponse reviennent tels quels.
* `GET /api/requests/mine` (`request_media`, ADR-0073, ADR-0089) — les demandes du compte en lots,
  les plus récentes d'abord : `{ "requests": [{ "requestIds", "mediaType", "tmdbId", "title",
  "posterPath", "seasons", "status", "seasonStatuses": [{ "seasonNumber", "status" }],
  "requestedAt", "updatedAt"?, "progress", "waiting"?: { "message", "releaseDate"?, "nextAttemptAt"? },
  "note"?, "requester"? }] }`. Un lot regroupe les lignes par saison d'une même série et d'un même
  compte ; `status` est `pending`, `approved`, `processing`, `partial`, `available` ou `declined`,
  `note` le motif d'un refus. Capacité `my_requests` (format en lots : `mediahub_requests`).
  `posterPath` est un chemin TMDB, ou l'adresse complète d'un autre hôte. Quand le compagnon n'en
  donne pas, Onyx le lit chez TMDB en tâche de fond : `null` à une première lecture, là ensuite.
  Avec sorraa, un lot en route porte `"transfer": { "step", "state", "progress", "count" }`, et un
  lot devenu disponible depuis moins de dix heures `"arrived": { "count", "importedAt", "recap":
  { "waitSeconds", "downloadSeconds", "importSeconds", "transferSeconds", "totalSeconds" } }` : ce
  qui vient d'arriver et le temps mis, que la carte de « Mes demandes » garde affichés.
  `waiting.message` est précisé par le serveur quand la raison tient à la sortie (une date attendue,
  une recherche prévue) : ce que TMDB dit des sorties du film (salle, numérique, Blu-ray) ou de la
  diffusion de la saison, puis le délai avant la prochaine recherche, dans la langue de l'appel.
  `GET /api/requests/media/:id` rend la même phrase. Une demande pas encore partie garde la phrase
  du compagnon.
* `GET /api/requests/access` (`request_media`, ADR-0089) — `{ "service", "version"?, "linked",
  "requestsByName", "can": { "read", "request", "readAllRequests", "moderate", "delete" } }`, les
  droits du compte MediaHub de même nom (OnyxHub : `request` seulement ; Overseerr et Jellyseerr :
  ceux du compte de même nom, sinon du compte de la clé). `readAllRequests`, `moderate`, `delete` et
  `interactiveSearch` ne sont vrais que pour qui a aussi `manage_settings` chez Onyx.
  `requestsByName` : MediaHub rend ses demandes à un compte sans homonyme chez lui, par son nom (la
  fonction `my-requests-by-name` de son ping) ; faux, elles partent sans se retrouver.
* `GET /api/requests/progress?tmdbId=&type=movie|tv` (`request_media`) — le téléchargement et
  l'import du titre, lus chez MediaHub (`GET /progress/:tmdbId`) : `{ "active", "downloading",
  "download": { "progress", "timeleft", "speed", "size", "sizeLeft", "releaseTitle" } | null,
  "imports": [{ "releaseName", "progress", "files", "filesDone", "size", "sizeDone", "sizeLeft",
  "current", "failed", "message" }] }`. Avec sorraa, `"transfers"` détaille en plus chaque release
  sur le parcours demandé, téléchargement, import, disponible (`stage`, `step`, `state`, `progress`,
  `download`, `import` ; nombres bruts, voir `contract/requests_progress.json`) : la réponse de
  MediaHub est rendue telle quelle. `"finished"` garde dix heures les releases arrivées, avec le
  temps mis à chaque étape (`recap`). `501` chez OnyxHub ou un MediaHub sans la route.
* `POST /api/requests/transfers/:id/import` (`manage_settings`) — relance l'import d'une release
  du suivi dont l'import a échoué ; MediaHub le remet en file chez sorraa. `200 { "status": "ok" }`,
  sinon l'erreur de MediaHub (`403`, `409` quand il n'y a rien à relancer). `501` avec un compagnon
  qui ne sait pas le faire.
* `GET /api/requests/all` (`manage_settings`, ADR-0089) — même forme que `mine`, tous comptes,
  avec `requester`. MediaHub exige en plus `read MediaRequest`. `501` avec OnyxHub.
* `POST /api/requests/moderation` (`manage_settings`, ADR-0089) — `{ "requestIds": [...],
  "action": "approve"|"decline"|"delete", "reason"? }` (60 lignes au plus) → `200 { "status": "ok" }`,
  ou l'erreur de MediaHub telle quelle (`403`, `409` déjà disponible…). `501` avec OnyxHub.
  Capacité `mediahub_requests` pour ces trois routes.
* `GET /api/requests/feed?after=<curseur>` (`manage_settings`, ADR-0077) — les demandes de tous les
  comptes faites depuis le curseur, sauf celles de l'appelant, `{ "cursor", "requests": [{ "id",
  "mediaType", "tmdbId", "title", "posterPath", "seasons", "requester", "requestedAt" }] }`. Les
  saisons d'une série demandées d'un geste font une entrée. Sans `after`, `requests` est vide et
  `cursor` pointe sur la dernière demande. Sert à la notification « Nouvelle demande » de l'app.
  `403` aussi quand le groupe de notifications du compte ne reçoit pas les nouvelles demandes (ADR
  2026-12-31-fytroz-seul-le-groupe-decide-des-notifications).
* Notifications instantanées (`RequireAuth`, capacité `push`, ADR 2026-12-24) — l'appareil s'abonne
  auprès de Google (Android) ou du relais du projet (iPhone, [`relay/`](../relay/README.md)) avec la clé
  du serveur, puis lui confie l'adresse obtenue. L'abonnement est celui de la session et disparaît
  avec elle.
  * `GET /api/me/push` — `{ "public_key", "kinds": ["tonight_idea", "new_request", "request_update"] }`.
    `kinds` : ce que ce serveur peut annoncer. Les deux derniers dépendent de son compagnon
    (`request_update` : MediaHub seulement).
  * `PUT /api/me/push` — `{ "endpoint", "p256dh", "auth", "language": "fr"|"en", "kinds": [...] }` →
    `204`. `400` quand l'adresse n'est ni celle de `fcm.googleapis.com` ni celle de `push.tsuky.ovh`.
    `password_reset: true` : l'app sait proposer un nouveau mot de passe, même déconnectée.
    `current_account: false` : le téléphone suit ce compte mais en montre un autre ; il ne reçoit pas son idée
    du soir.
    `live_start` : l'adresse qui lance une activité en direct sur un iPhone ; `""` quand il n'en veut pas,
    absente pour garder la précédente. `live_downloads: true` : l'app montre toutes les demandes sur une carte.
    `live_progress: true` : l'app montre chaque pourcentage d'un téléchargement sans ramener une notification
    balayée (Android). Sans lui, l'appareil ne reçoit que les paliers de 5 %.
  * `DELETE /api/me/push` → `204`.
  * `new_request` ne part qu'aux comptes `manage_settings`, `request_update` qu'au demandeur,
    `tonight_idea` tous les trois à six jours, entre 19 h et 22 h dans le fuseau du serveur (`TZ`) : la première
    idée de l'accueil, jamais dans les deux heures qui suivent une autre notification. Le message
    chiffré est décrit par `contract/push_message.json`.
  * **Configuration :** `PUSH_NOTIFICATIONS` (`on` par défaut). `off` retire la capacité, et les routes
    `GET` et `PUT` répondent `501`.
* Notifications du compte (`RequireAuth`, capacités `notification_center` et `notification_kinds`, ADR
  2026-12-25-fytroz-notifications-par-groupes et
  2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes). Les formes sont dans `contract/notification_*.json`.
  * `GET /api/me/notifications[?after=<revision>]` — la cloche du compte, sur 14 jours. Avec `after`, attend
    jusqu'à 25 secondes qu'elle change. `POST /api/me/notifications/read` — `{ "ids": [...] }`, vide pour tout.
  * `GET`/`PUT /api/me/notifications/settings` — le groupe du compte, son silence et ses autres
    moments, ses appareils, et chaque sorte avec son exemple et `on` si son groupe la reçoit. `PUT …/devices/:id` coupe un appareil, `POST …/sample` envoie
    un essai.
  * `GET`/`POST /api/notification-groups`, `PUT`/`DELETE /api/notification-groups/:id` (`manage_users`) — les
    groupes, leurs membres et `kinds`, la réponse de chaque sorte (`{"request_ready": true, …}`). Une sorte
    absente d'un `PUT` garde sa réponse. `name_server` (faux au départ) ajoute le nom du serveur aux
    notifications d'un téléphone qui en suit plusieurs.
  * `PUT /api/me/push/live` — `{ "thread", "endpoint" }`, l'adresse d'une activité en direct de l'iPhone.
    `thread` vaut `downloads` pour la carte commune à toutes les demandes (capacité `live_downloads`, ADR
    2026-12-30-fytroz-une-seule-carte-en-direct-pour-toutes-les-demandes), ou celui d'une demande. Un téléphone
    qui montre la carte ne reçoit pas en plus la notification.
  * `POST /api/push/live` (sans session) — `{ "code", "endpoint" }` : la même chose pour une activité que le
    serveur a lancée, `code` étant celui de la carte chiffrée. `404` quand le téléchargement est fini. Voir
    l'ADR 2026-12-29-tsuky-lancer-le-direct-iphone-sans-ouvrir-l-app.
* `GET /api/tonight` (`RequireAuth`, capacité `tonight`, ADR 2026-12-25-fytroz-une-idee-pour-ce-soir) — les
  idées du soir du compte, trois au plus, films et séries :
  `{ "ideas": [{ "media": {...}, "genres": [53], "because": "titre vu" }], "idea": {...} }`. Les mêmes toute
  la journée, qui commence à 6 h. `because` est vide quand rien de ce que le compte a vu ne ressemble au
  titre. `idea` est le premier film, ou `null`, pour une app d'avant. Un profil enfant n'a que des titres de
  son âge.
* `POST /api/tonight/next` — `{ "media_id", "seen": false }`, une idée affichée : l'écarte et rend les idées,
  une autre à sa place. `seen` la met d'abord dans l'historique, une série avec tous ses épisodes.
* `off`, dans ces réponses, dit qui a coupé les idées (ADR 2026-12-28-fytroz-couper-les-idees-du-soir) : `self`,
  `admin` ou `server`, vide sinon. `ideas` est alors vide et la notification du soir ne part pas.
  * `PUT /api/me/tonight` — `{ "enabled": false }` : coupe ou remet les siennes, et rend les idées. `403` quand un
    administrateur les a coupées.
  * `PUT /api/users/:id/tonight` (`manage_users`) — le même corps pour un autre compte, et rend sa fiche, où
    `tonight_off` vaut `self`, `admin` ou vide.
  * `tonight_enabled` dans `GET/PUT /api/settings` (`manage_settings`) — pour tout le serveur, sans toucher au choix
    de chaque compte.
* `GET /api/library/tmdb-index` (`RequireAuth`, ADR-0073) — `{ "movies": { "<tmdb>": id },
  "shows": { "<tmdb>": id } }`, la plus ancienne fiche de chaque titre. L'app web ouvre une fiche
  depuis `?movie=ID` ou `?show=ID`. Capacité `library_tmdb_index`.
* `GET /api/library/shows/:tmdb/episodes` (`RequireAuth`, ADR-0082) — `{ "seasons": { "<n>": [épisodes] } }`,
  les épisodes d'une série qui ont un fichier, tous dossiers confondus. Sert au compagnon pour marquer
  « Disponible » ce qu'Onyx peut lire. Capacité `library_show_episodes`.
* `POST /api/integrations/mediahub/events` (sans compte, ADR-0089) — l'adresse à régler dans
  `ONYX_WEBHOOK_URL` chez MediaHub. Exige `Authorization: Bearer <mediahub_api_key>` et
  `X-MediaHub-Signature: sha256=<HMAC-SHA256 du corps, clé d'intégration>` (`401` sinon). Corps
  `{ "id", "event", "apiVersion", "occurredAt", "data" }` → `202 { "status": "accepted" }`. Une
  livraison (`X-MediaHub-Delivery`) n'est appliquée qu'une fois. `media.imported` oublie le statut en
  cache du titre et avance le moniteur sur ses chemins (et sur `previousPaths`, les anciens chemins d'un
  renommage) ; son `episodeGroupId`, quand il est là (sorraa), devient l'ordre d'épisodes de la série
  (ADR 2026-12-07-tsuky-ordre-des-episodes-d-une-serie) ; `request.created`, `request.status_changed`
  et `request.deleted` oublient le statut en cache ; un évènement inconnu est accepté sans effet.
  Capacité `mediahub_events`.
* `GET /api/integrations/mediahub/users`, `/movies`, `/shows`, `/counts`, `GET|PUT /api/integrations/mediahub/link`
  (sans compte, `Authorization: Bearer <mediahub_api_key>`, ADR-0102) — ce que MediaHub lisait avec
  la session d'un administrateur Onyx. `users` → `{ "users": [{ "id", "username", "is_owner",
  "permissions", "avatar" }] }` ; `movies` et `shows` → même forme que `/api/movies` et `/api/shows`,
  avec la progression du compte d'`X-Player-Id` (sans en-tête ou id inconnu : aucune) ; `counts` →
  `{ "movies", "shows", "episodes" }` (un titre en plusieurs versions compte une fois, un épisode
  sans fichier ne compte pas) ; `link` → `{ "mediahub_url", "mediahub_api_key_hint", "server_version" }`. `PUT`
  prend `{ "mediahub_url"?, "mediahub_api_key"? }` (`400` adresse non http(s) ou clé de moins de 32
  caractères) : présenter la clé actuelle suffit pour en poser une nouvelle. `401` sans la bonne clé.
  Capacité `mediahub_directory`.
* `POST /api/integrations/mediahub/holdings` (sans compte, `Authorization: Bearer <mediahub_api_key>`,
  ADR 2026-12-01-fytroz-ce-qu-onyx-detient-tout-ou-rien) : ce que la bibliothèque détient des titres
  nommés, tout ou rien. Corps `{ "movies": [tmdb], "shows": [tmdb] }` (500 au plus en tout) → `{ "movies":
  [{ "tmdb_id", "files" }], "shows": [{ "tmdb_id", "seasons": [{ "season_number", "episodes" }] }],
  "unidentified": { "movies": [titres], "shows": [titres] }, "totals": { "movies", "episodes" } }`. Chaque
  identifiant demandé a sa ligne ; `unidentified` liste les titres lisibles sans identifiant TMDB. MediaHub
  supprime une demande sur cette réponse : `500` à la première ligne illisible, `503` pendant un parcours,
  sans bibliothèque déclarée, ou si un dossier de bibliothèque est absent ou vide ; `400` sans titre, avec
  un identifiant impossible ou trop de titres. Rien n'est écrit. Un serveur plus ancien répond `404`.
* `GET /api/integrations/mediahub/storage`, `GET|DELETE /api/integrations/mediahub/storage/:id`
  (sans compte, `Authorization: Bearer <mediahub_api_key>`, ADR-0114) — le gestionnaire de stockage de
  MediaHub. La liste → `{ "movies": [...], "shows": [...] }`, chaque ligne `{ "id", "type", "title",
  "tmdb_id"?, "path", "size", "episode_count"?, "added_at"?, "last_played_at"? }` (taille en octets,
  série : somme de ses épisodes avec fichier, dernière lecture tous comptes confondus, dates RFC 3339).
  Le détail d'un film ou d'une série → `{ "id", "type", "title", "overview"?, "release_date"?,
  "duration"?, "path"?, "seasons": [{ "id", "number", "title", "size", "episode_count", "path" }],
  "viewers": [{ "user_id", "username", "finished", "last_played_at"?, "position_seconds",
  "duration_seconds", "watched_episodes"?, "total_episodes"?, "seasons"?: [{ "number", "total",
  "watched" }], "current_episode"?: { "season", "episode", "position_seconds", "duration_seconds",
  "finished" } }] }` (`current_episode` : l'épisode lu en dernier, séries seulement) (`404` pour une saison ou un épisode). `DELETE` (film, série, saison ou épisode)
  supprime les fichiers du disque, le dossier qui ne contient plus de vidéo (jamais la racine d'une
  bibliothèque) et les lignes du catalogue → `{ "files_removed", "bytes_freed" }` ; un fichier déjà
  absent compte comme supprimé. `404` média inconnu, `409` fichier hors des bibliothèques de films et
  de séries, `500` fichier impossible à supprimer. Capacité `mediahub_storage`.
* `GET /api/admin/storage`, `GET|DELETE /api/admin/storage/:id` (`delete_media`, ADR-0115) — le même
  gestionnaire dans l'administration de l'app. La liste → `{ "items": [...], "requests_available" }`,
  films puis séries, chaque ligne comme ci-dessus plus `"poster_url"?` et `"requests": [{ "requester",
  "requested_at"?, "status", "seasons"? }]` (les demandes MediaHub du titre, lues au nom de
  l'administrateur ; `requests_available` faux quand MediaHub n'est pas configuré ou n'a pas répondu
  en 6 s). Chaque ligne dit aussi `"release_date"?`, `"duration"?` (un film, en secondes), `"season_count"?`
  (les saisons qui ont un fichier) et `"seen_by_requesters"` (tous ceux qui l'ont demandé l'ont fini). La liste
  porte `"space"?: { "total_bytes", "free_bytes" }`, les disques des bibliothèques de films et de séries, chacun
  une fois ; absent si aucun ne se mesure. Le détail est celui de `/api/integrations/mediahub/storage/:id`. `DELETE` (film, série ou
  saison) demande d'abord à MediaHub (`POST /library/removals`) de retirer le titre de sorraa ou de
  Radarr/Sonarr et d'en supprimer les demandes, puis efface les fichiers → `{ "files_removed",
  "bytes_freed", "mediahub": { "manager", "managerRemoved", "requestsRemoved" } | null }` (`null` sans
  MediaHub configuré ou sans TMDB). `424` `{ "error", "uncertain"? }` si MediaHub échoue, est trop ancien ou
  refuse : Onyx n'efface rien. `uncertain` : le retrait est parti sans qu'on en sache l'issue (pas de réponse à
  temps, page d'un proxy), et ce n'est pas un échec. Jamais `502` ni `504`, dont un proxy remplace le corps.
  `409` (fichier hors bibliothèque, film ou série que quelqu'un regarde, toutes versions comprises, titre déjà en
  cours de suppression : `uncertain`) est rendu avant tout appel à MediaHub. Une suppression partie va à son terme même si l'app raccroche. La liste porte
  `"deletion_blocked"?`, prêt à afficher : pourquoi aucun titre ayant un TMDB ne pourra être supprimé (MediaHub
  sans la route du retrait, OnyxHub, clé absente ou refusée, compte sans le droit). L'app grise alors ses boutons. La liste dit aussi qui regarde chaque titre (`"playing_by": [noms]`) et si la case
  « Arrêter le suivi » a un sens (`"tracking_choice"`, la fonction `removal-keep-tracking` du ping de
  MediaHub). `DELETE …?stop_tracking=false` garde le titre chez le gestionnaire : MediaHub n'oublie que
  les demandes (`POST /library/removals/requests`) et Onyx efface les fichiers, après avoir vérifié
  qu'il peut écrire ; `424` avec un MediaHub qui ne connaît pas cette route.
* `POST /api/integrations/onyxhub/imported` (sans compte, `Authorization: Bearer <mediahub_api_key>`,
  ADR-0074) — l'équivalent pour OnyxHub : `{ "tmdbId", "mediaType", "paths": [...] }` (100 au plus)
  → `202 { "status": "queued" }`. Capacité `onyxhub_import_signal`.

#### ➡️ Profil connecté
* **Route :** `GET /api/auth/me` — même charge utile que `user` ci-dessus. `avatar` vaut `""`
  (l'initiale), `"preset:<clé>"` (un avatar de la galerie de l'app) ou `"photo:<version>"`.

#### ➡️ Image de profil (ADR-0078, capacité `avatars`)
* `PUT /api/me/avatar` — corps `{ "preset": "cat" }` (clé `[a-z0-9-]{1,32}`), ou `""` pour revenir
  à l'initiale. Efface la photo envoyée auparavant. Rend le compte, comme `/api/auth/me`.
* `POST /api/me/avatar/photo` — octets bruts d'une image JPEG ou PNG dans le corps (1 Mo, 2048 px
  de côté au plus). Le contenu est décodé avant d'être gardé ; `400` sinon. Rend le compte.
* `GET /api/users/:id/avatar` (`RequireAuth`) — la photo d'un compte du serveur, `404` sans photo.
  Toute session du serveur la lit ; l'URL porte la version, d'où `Cache-Control: immutable`.

#### ➡️ Nom et code du profil (ADR 2026-12-02-tsuky-mon-compte-et-son-profil, capacité `account_profile`)
* Le compte dit aussi `created_at` (le jour de sa création, absent si on ne le connaît pas) et
  `profile_locked` (« Qui regarde ? » demande un code avant de l'ouvrir).
* `PUT /api/me/username` — corps `{ "username": "Léa" }`, 32 caractères au plus. `409` si un
  autre compte porte ce nom à la casse près. Les sessions restent valides. Rend le compte.
* `PUT /api/me/profile-pin` — corps `{ "pin": "4821" }` (4 chiffres), ou `""` pour retirer le
  code. Rend le compte.
* `POST /api/me/profile-pin/verify` — corps `{ "pin": "4821" }`. `204` si le code ouvre le profil
  (ou qu'il n'en a pas), `403` sinon, `429` après cinq mauvais codes par compte.

#### ➡️ Mes statistiques (« Mes stats », ADR 2026-11-26-tsuky-statistiques-personnelles)
* **Route :** `GET /api/me/stats` (`RequireAuth`, sans droit) — ce que le compte a regardé, à
  lui seul. Paramètres : `days` (1 à 365, 30 par défaut), `tz_offset` (minutes, pour découper
  les jours dans le fuseau de l'appareil), `all=1` pour tout l'historique (de la première
  lecture à aujourd'hui, dix ans au plus ; `days` est alors ignoré).
* **Réponse :** la forme de `GET /api/admin/stats` sans `top_users`, plus `personal` :
  `previous` (la période d'avant, absente avec `all=1`), `streak { current, best }` (jours
  d'affilée sur tout l'historique), `weekday_hour` (7 × 24 secondes, lundi d'abord),
  `longest_play`, `marathon` (le plus d'épisodes d'une série en un jour, deux au moins),
  `shows` (6 au plus : `episodes_seen` / `episodes_total` selon la progression, saison 0 exclue)
  avec `shows_count` et `shows_finished`, `unfinished_movies` (5 au plus, `percent`),
  `average_movie_seconds`, `decades`, `genres` (identifiants TMDB, ceux des séries repliés sur
  ceux des films ; vides tant que la tâche de fond ne les a pas lus), `devices` (par nom
  d'appareil, `secondary` = l'application), `lifetime { plays, watched_seconds, longest_play,
  most_rewatched }`. Un serveur plus ancien n'envoie pas `personal`.
* `personal.sessions` est le détail par séance (ADR 2027-01-02-fytroz-mes-stats-en-mosaique) :
  `titles` (`id` absent si le titre a quitté le catalogue, `title`, `movie`, `poster_url`,
  `year`, `genres`, `episodes_seen` / `episodes_total` d'une série, `percent` d'un film à finir),
  `devices` (`name`, `client` sans sa version) et `plays` : `title` et `device` sont des rangs
  dans ces deux listes, `media` distingue les épisodes (négatif si le fichier a disparu), `at`
  est l'heure de l'appareil sans fuseau, `watched_seconds`. Les séances remontent une période
  plus tôt que les autres chiffres, sauf avec `all=1`. Absent d'un serveur plus ancien.
* Les genres viennent d'une tâche de fond (`indexer.RunGenreFiller`) qui lit `/movie/:id` et
  `/tv/:id` chez TMDB par lots de 40 et les garde dans `media_genres` ; une nouvelle
  identification (`rematch`) les fait relire.

#### ➡️ Rétro de fin d'année (ADR 2026-11-26-tsuky-retro-annuel, capacité `retro`)
Compte du 1er janvier au 30 novembre (fuseau de l'appareil), visible du 1er décembre au
15 janvier (heure du serveur). `ONYX_RETRO_PREVIEW=1` l'ouvre hors saison, pour tester.
Toutes les routes sont en `RequireAuth`, sans droit : chacun ne lit que le sien.
* `GET /api/me/retro?tz_offset=<minutes>` — pour l'accueil : `{ year, open, eligible, seen,
  ends_at }`. Hors saison, `open` est faux et c'est l'année du prochain Rétro.
* `GET /api/me/retro/:year?tz_offset=<minutes>` — le Rétro complet, `404` hors saison ou pour
  une autre année. `eligible` est faux sous 5 h de lecture, et le reste est alors vide.
  Sinon : `watched_seconds`, `plays`, `titles`, `movie_seconds`, `top` (5 au plus, regroupés
  par série : `media_id`, `title`, `media_type` `show`/`movie`, `poster_url`,
  `watched_seconds`, `episodes`, `times` = fois vu à moitié au moins), `months` (12),
  `hours` (24), `weekdays` (7, lundi d'abord), `marathon`, `first_play` et `latest_night`
  (`{ title, at }`, `at` en `AAAA-MM-JJTHH:MM` à l'heure de l'appareil ; la plus tardive
  commence entre 0 h et 5 h), `devices`, `direct_percent`, `archetype` (`marathon`,
  `night_owl`, `cinephile`, `explorer`, `weekend`, `good_audience`), `server { members,
  watched_seconds, rank, top_title, top_title_viewers }` (agrégats, sans nom).
  Gardé une heure en mémoire.
* `POST /api/me/retro/:year/seen` — `204`. Le Rétro est vu : l'accueil retire sa diapo et
  l'anneau de l'avatar sur tous les appareils du compte.

#### ➡️ Calendrier « À venir » (ADR 2026-11-27-tsuky-calendrier-sorties-serveur, capacité `calendar`)
Les sorties qui concernent le compte, jamais toutes celles du monde : les séries dont il a
lancé un épisode dans l'année (`watching`), celles qu'il suit à la main (`followed`), et
ses demandes au compagnon, séries et films, refus exclus (`request`). La bibliothèque n'y
ajoute rien d'elle-même : un compte neuf part d'un calendrier vide (ADR
2026-12-30-fytroz-calendrier-sans-series-d-office). Une série retirée n'y revient pas
d'elle-même. Dates TMDB, gardées 3 h (séries) et 6 h (films) en mémoire. Toutes les routes
sont en `RequireAuth`.
* `GET /api/calendar?from=AAAA-MM-JJ&to=AAAA-MM-JJ&today=AAAA-MM-JJ` — par défaut
  aujourd'hui −31 j à +180 j, 400 j au plus. `today` est le jour de l'appareil.
  Réponse `{ from, to, today, entries, followed }`. `entries` triées par date : `id`
  (`tv:<tmdb>:s<n>e<n>` ou `movie:<tmdb>`), `kind` `show`/`movie`, `source`, `tmdb_id`,
  `media_id` (fiche de la bibliothèque, 0 sinon), `episode_media_id` (épisode présent,
  0 sinon), `title`, `air_date`, `season_number`, `episode_number`, `episode_name`,
  `episode_type` (`premiere`, `finale` ou vide), `release_type` (`digital`, `physical`,
  `theatrical`, films seulement), `poster_url`, `still_url`, `ready` (déjà sur le serveur).
  `followed` : les séries du calendrier, `{ tmdb_id, media_id, title, source, poster_url,
  next_air_date, next_season, next_episode, next_entry_id }`. Une série dont TMDB n'a pas
  répondu en 6 s manque à ce chargement et arrive au suivant.
* `PUT /api/calendar/follows/:tmdbId` — `204`. Suit la série, ou la remet après un retrait.
* `DELETE /api/calendar/follows/:tmdbId` — `204`. La retire, même regardée ou demandée.

#### ➡️ Changer son mot de passe
* **Route :** `POST /api/auth/password`
* **Corps (JSON) :** `{ "current_password": "…", "new_password": "…" }`

#### ➡️ Supprimer son compte
* **Route :** `POST /api/auth/account/delete`
* **Corps (JSON) :** `{ "password": "…" }`
* Suppression dure, en cascade (progression, sessions, dispositions du lecteur). `401` si le mot
  de passe est faux, `403` pour le propriétaire, qui doit d'abord transférer la propriété.

---

### 📺 1 ter. Appairage d'un téléviseur (QR code)

Un téléviseur n'a pas de clavier : il ne saisit jamais de mot de passe. Il ouvre un appairage,
affiche le code court en QR, et attend qu'un téléphone **déjà connecté** l'approuve. La session est
créée au moment de l'approbation, sous l'identité de celui qui approuve — la TV hérite donc
exactement de son compte et de ses droits.

La forme est celle du device flow OAuth (RFC 8628) : `start` → `poll` → `approve`.

Décisions détaillées : `docs/adr/0003-android-tv-et-appairage-par-qr-code.md`.

#### ➡️ Ouvrir un appairage (depuis la TV, non authentifié)
* **Route :** `POST /api/auth/device/start`
* **Corps (JSON) :** `{ "device_name": "Salon" }` — facultatif, purement cosmétique.
* **Réponse :** `{ "device_code": "…", "user_code": "ABCD2FGH", "expires_in": 300, "interval": 2 }`

`device_code` est le secret de 256 bits que seule la TV détient ; `user_code` est la moitié courte,
affichée à l'écran et encodée dans le QR. Le QR pointe sur `<serveur>/?tv=<user_code>`, composé
côté client — derrière un proxy le serveur ignore sa propre adresse publique.

#### ➡️ Interroger l'appairage (depuis la TV, non authentifié)
* **Route :** `POST /api/auth/device/poll`
* **Corps (JSON) :** `{ "device_code": "…" }`
* **Réponse :** `{ "status": "pending" | "expired" | "approved", "token": "…", "user": {…} }`

`token` et `user` ne sont servis que sur `approved`, et **une seule fois** : la récupération
consomme l'appairage. Un code inconnu et un code déjà consommé répondent tous deux `expired`.

#### ➡️ Décrire un code en attente (depuis le téléphone)
* **Route :** `GET /api/auth/device/pending?code=ABCD2FGH`
* **Réponse :** `{ "user_code": "…", "device_name": "Salon", "expires_in": 240 }`

#### ➡️ Approuver / refuser (depuis le téléphone)
* **Routes :** `POST /api/auth/device/approve` · `POST /api/auth/device/deny`
* **Corps (JSON) :** `{ "user_code": "ABCD2FGH" }` — tiret, minuscules et espaces sont tolérés.

Un code vit **5 minutes**, fait 8 caractères tirés d'un alphabet de 32 symboles sans `I`, `O`, `0`
ni `1`, et ne peut être approuvé qu'une fois : deux téléphones qui lisent le même écran ne
produisent pas deux sessions.

#### Côté application

Le même APK s'installe sur téléphone et sur Android TV (`LEANBACK_LAUNCHER`, écran tactile déclaré
facultatif). Le mode télécommande est détecté au démarrage et forçable dans **Paramètres →
Téléviseur → Mode télécommande**. Sur la TV, l'écran de connexion affiche le QR ; le formulaire mot
de passe reste accessible à un bouton, pour le premier compte d'un serveur vierge. Depuis un
téléphone, **menu compte → Connecter une TV** permet aussi de taper le code à la main.

L'**Apple TV** a sa propre cible (`app/tvos/`, construite avec flutter-tvos) et la même interface
à la télécommande : Siri Remote, manette ou clavier, avec les mêmes touches qu'Android TV. Le
lecteur y est AVPlayer, alimenté en HLS par le serveur, qui recopie les pistes au lieu de les
ré-encoder. Build, installation et limites : [ADR-0028](docs/adr/0028-cible-apple-tv.md) et
`scripts/build-tvos-ipa.sh`.

---

### 👥 1 bis. Droits, utilisateurs & invitations

Sept permissions indépendantes par compte : `manage_settings`, `manage_library`, `manage_users`,
`delete_media`, `invite_users`, `request_media` (seule accordée par défaut) et `share_media`
(créer des liens de partage publics, section 5 bis). « Administrateur »
n'est qu'un raccourci d'interface qui les coche toutes.

Le **propriétaire** (premier compte) est asymétrique : il peut retirer ses droits à n'importe quel
administrateur, personne ne peut lui retirer les siens. Il peut transférer son statut. Le serveur
refuse par ailleurs toute opération qui ne laisserait plus aucun compte avec `manage_users`.

Décisions détaillées : `docs/adr/0001-user-permissions-and-invitations.md`.

* `GET /api/users` — liste des comptes et de leurs droits (`manage_users`).
* `PUT /api/users/:id/permissions` — corps `{ "permissions": {…}, "invite_grants": {…} }`.
* `PUT /api/account-rights` (capacité `account_rights`, ADR
  2027-01-02-fytroz-un-profil-par-defaut-et-plusieurs-comptes-d-un-coup) — les droits de plusieurs comptes :
  `{ "user_ids": [2, 3], "grant": ["share_media"], "revoke": ["delete_media"] }`. Un droit absent des deux listes
  ne change pas. Rend les fiches à jour ; un seul compte refusé, et aucun ne change.
* `GET /api/account-defaults`, `PUT /api/account-defaults` (même capacité) — `{ "permissions": {…} }`, le profil par
  défaut : les droits d'un compte qui arrive. Jamais `manage_users` (`400`).
* `POST /api/users/:id/password` — réinitialisation ; ferme toutes les sessions du compte visé.
* `GET /api/users/:id/password-reset` (capacité `password_reset`, ADR
  2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe) — `{ "phones": [{ "id", "name", "client",
  "signed_out_at" }] }` : les téléphones joignables, dont ceux déconnectés d'eux-mêmes depuis moins de 90 jours.
* `POST /api/users/:id/password-reset` — `{ "phones": ["id", …] }` ; ouvre une autorisation de 30 minutes à la
  place de la précédente, l'envoie à ces téléphones et rend `{ "token", "expires_in", "sent" }`. Le lien est
  `<adresse>/?reset=<token>`.
* `POST /api/auth/password-reset/check` — sans session, `{ "token" }` → `{ "username", "expires_in" }`, `410` quand
  l'autorisation a expiré ou servi.
* `POST /api/auth/password-reset` — sans session, `{ "token", "new_password" }`. Usage unique ; ferme les sessions du
  compte et n'en ouvre pas : l'app se connecte ensuite normalement, code à deux étapes compris.
* `DELETE /api/users/:id/otp` — retire la validation en deux étapes d'un compte qui a perdu son
  téléphone. Celle du propriétaire, seul le propriétaire la retire.
* `DELETE /api/users/:id` — suppression dure, en cascade. Ni le propriétaire, ni soi-même.
* `POST /api/users/:id/transfer-ownership` — réservé au propriétaire.

Invitations (`invite_users` ou `manage_users`) : liens **à usage unique**, valables **7 jours**,
révocables. Les droits accordés sont figés à la création et proviennent du **gabarit**
(`invite_grants`) fixé par un administrateur, ou du profil par défaut quand ce gabarit est vide — celui
qui invite ne les choisit pas, ce qui empêche le droit d'inviter de devenir un chemin vers
l'administration. Une demande d'accès acceptée suit la même règle.

* `GET /api/invitations` — ses propres liens ; tous les liens avec `manage_users`.
* `POST /api/invitations` — génère un lien.
* `DELETE /api/invitations/:token` — révoque un lien en attente.

Retirer `invite_users` à un compte révoque en cascade ses liens en attente ; modifier son gabarit
n'affecte que les liens futurs.

#### 🧒 Profil enfant (ADR 2026-12-18-fytroz-profil-enfant)

Un compte qui porte un âge (`child_max_age` dans sa fiche, 0 pour un compte ordinaire) ne voit que
les titres conseillés jusqu'à cet âge et n'a aucun droit. Un titre dont l'âge est inconnu lui est
caché, et sa fiche répond `404` comme si elle n'existait pas. Capacité `child_profiles` sur
`/api/ping`.

* `PUT /api/users/:id/child-mode` — corps `{ "max_age": 10 }`, de 1 à 17 ; 0 retire le mode et rend
  ses droits au compte (`manage_users`). `409` sur le propriétaire ou un titulaire de
  `manage_users`.
* `GET /api/media/:id/age` — `{ "tmdb_age": 12, "manual_age": null }` pour un film ou une série
  (`manage_library`).
* `PUT /api/media/:id/age` — corps `{ "manual_age": 10 }`, de 0 (tous publics) à 18 ; `null` rend la
  main à TMDB (`manage_library`).

L'âge vient des classifications de TMDB, lues en tâche de fond : la plus stricte de la France, de
l'Allemagne, du Royaume-Uni et des États-Unis. Toute nouvelle route ouverte à un compte doit dire
comment elle tient la limite (`codeguard/child_routes_test.go`).

Un profil enfant peut avoir des parents, qui lui ouvrent des titres quel que soit leur âge (ADR
2026-12-18-fytroz-parent-d-un-profil-enfant). Capacité `child_guardians` sur `/api/ping` ; la fiche
d'un compte porte ses `guardians` et ses `children`, des listes de `{ "id", "username" }`.

* `PUT /api/users/:id/guardians` — corps `{ "guardian_ids": [5] }`, la liste entière ; vide, elle
  n'en laisse aucun (`manage_users`). `409` sur un compte qui n'est pas un profil enfant, `400` si un
  parent est lui-même un profil enfant ou n'existe pas.
* `GET /api/media/:id/children` — ce que les enfants de l'appelant voient d'un film ou d'une série :
  `{ "age": 16, "children": [{ "id", "username", "added", "hidden", "selection_only", "visible" }] }`.
* `PUT /api/media/:id/children/:child` — ajoute le titre à l'enfant ; un épisode ajoute sa série.
* `PUT /api/media/:id/children/:child/hidden` — le lui cache, même s'il est de son âge.
* `DELETE /api/media/:id/children/:child` — efface ce choix, ajouté ou caché : l'âge décide de
  nouveau.

Ces quatre dernières routes ne demandent aucun droit : l'appelant doit être un parent de l'enfant,
sinon `404`. La réponse est toujours la même forme.

**La page de l'enfant** (ADR 2026-12-18-fytroz-la-page-de-l-enfant, capacité `child_page`) suit la
même règle. Chaque route rend la page à jour : le profil, `screen_time`, `titles` (ajoutés ou cachés)
et `history`.

* `GET /api/me/children/:id` — la page.
* `PUT /api/me/children/:id` — corps `{ "max_age": 10, "selection_only": false }`. Avec
  `selection_only`, l'enfant ne voit que les titres ajoutés. `max_age` va de 1 à 17 : retirer le mode
  enfant reste à `manage_users`.
* `PUT /api/me/children/:id/screen-time` — corps `{ "week_minutes": 420, "days": [{ "minutes": 90,
  "bedtime": "20:30" }, …] }`, sept jours à partir du lundi. `minutes` vaut `null` sans limite et 0
  pour un jour sans écran ; `bedtime` est vide sans coucher.
* `POST /api/me/children/:id/extra-time` — corps `{ "minutes": 30 }` : laisse l'enfant regarder encore
  ce temps-là, quoi que disent les règles. Redonné, il s'ajoute ; 0 le reprend.
* `GET /api/me/screen-time` — le temps d'écran du compte lui-même, que lit le lecteur de l'enfant :
  `over` (`day`, `week`, `bedtime` ou vide), `remaining_seconds` (`null` sans limite), `resumes_at`…

Une journée commence à 6 h, à l'heure du serveur (`TZ`). Le temps écoulé, les tickets de lecture et
de diffusion répondent `423`, ceux en circulation sont retirés, et lancer un titre sur l'appareil de
l'enfant répond `423` aussi. Les téléchargements continuent. Sur `/api/home`, un profil enfant reçoit
aussi `added_for_you` : ce que ses parents ont ajouté depuis trente jours.

#### 📣 Message aux utilisateurs (ADR-0069)

Un administrateur écrit un message ; chaque compte le voit en grand à sa prochaine ouverture de
l'app, une seule fois. Le serveur annonce la capacité `announcements` sur `/api/ping`.

* `GET /api/me/announcement` — `{ "announcement": { "id", "title", "message", "created_at" } }`
  si le compte ne l'a pas encore fermé, sinon `{ "announcement": null }`.
* `POST /api/me/announcement/seen` — corps `{ "id": 3 }` ; la marque ne recule jamais.
* `GET /api/announcement` (`manage_settings`) — le message en cours, lu ou non.
* `PUT /api/announcement` (`manage_settings`) — corps `{ "title": "…", "message": "…" }`
  (titre facultatif, 120 caractères ; message obligatoire, 4 000 caractères). Remplace le
  précédent et le remontre à tous, sauf à son auteur.
* `DELETE /api/announcement` (`manage_settings`) — retire le message.

#### 🔖 Listes : « À regarder plus tard » et listes partagées (ADR-0070)

Chaque compte a une liste `watch_later`, créée à la première lecture, et peut en composer
d'autres (`custom`). Une liste partagée (`is_shared`) se lit par tous les comptes du serveur ;
seul son propriétaire la modifie, et une liste privée répond 404 aux autres. Un élément est un
film ou une série, sur le serveur (`media_id`) ou seulement dans le catalogue TMDB : ce dernier
se rattache tout seul à la fiche qui arrive avec le même `tmdb_id`. Le serveur annonce la
capacité `watch_lists` sur `/api/ping`.

* `GET /api/lists` — `{ "mine": [liste…], "shared": [liste…] }`, « à regarder plus tard » en
  tête. Une liste : `{ "id", "kind", "name", "description", "is_shared", "is_mine",
  "owner": { "id", "username" }, "item_count", "posters": [4 au plus], "updated_at" }`.
  Avec `?media_id=12` ou `?tmdb_id=603&media_type=movie`, chacune de `mine` porte
  `contains_item_id` (0 si le titre n'y est pas).
* `POST /api/lists` — corps `{ "name": "Mes recos", "description": "", "is_shared": true }`
  (nom de 80 caractères, description de 500, 200 listes par compte) → la liste, `201`.
* `GET /api/lists/:id` — la liste et `items`, du plus récent ajout au plus ancien :
  `{ "id", "media_type": "movie"|"show", "tmdb_id", "title", "poster_url", "release_date",
  "added_at", "media_id", "media" }`. `media_id` vaut 0 quand le serveur n'a pas le titre ;
  sinon `media` est sa fiche, avec la progression du compte qui lit.
* `PUT /api/lists/:id` — même corps que la création. « À regarder plus tard » ne garde que
  `is_shared`.
* `DELETE /api/lists/:id` — supprime la liste ; `409` pour « à regarder plus tard ».
* `POST /api/lists/:id/items` — `{ "media_id": 12 }` pour une fiche du serveur, ou
  `{ "tmdb_id": 603, "media_type": "movie"|"show", "title": "…", "poster_path": "/abc.jpg",
  "release_date": "1999-03-31" }` pour un titre du catalogue. Un titre déjà présent revient tel
  quel. 1 000 titres par liste. Avec `"season_number": 2`, l'élément est cette seule saison de
  la série (ADR `2026-12-07-fytroz-une-saison-se-range-dans-une-liste`, capacité
  `watch_list_seasons`) : la série et chacune de ses saisons sont des éléments distincts, `400`
  pour un film. L'élément porte alors `season_number`, garde le titre et l'affiche de la série,
  et ne compte « vu » et ses épisodes que sur cette saison ; `media_id` vaut 0 tant que le
  serveur n'a aucun épisode de la saison.
* `GET /api/list-seasons?media_id=12` (ou `?tmdb_id=84958`) — les saisons d'une série qu'on peut
  ranger une à une : `{ "seasons": [{ "season_number", "name", "episode_count", "air_date",
  "on_server" }] }`, celles de TMDB sans les épisodes spéciaux, ou celles du serveur quand TMDB
  ne répond pas. `404` si `media_id` n'est pas une série.
* `DELETE /api/lists/:id/items/:item` — retire un titre.
* `PUT /api/lists/:id/items` — `{ "section_id": 3, "item_ids": [8, 5] }` range ces titres dans
  la catégorie (`0` : hors catégorie), dans cet ordre, à la suite de ceux qu'elle garde : nommer
  toute la catégorie la réordonne. `404` pour une catégorie d'une autre liste, `400` pour un
  titre qui n'est pas de la liste.
* `POST /api/lists/:id/sections` — `{ "name": "Phase 1" }` (60 caractères, 50 catégories par
  liste) → `{ "id", "name", "position" }`, `201` ; `409` si la liste a déjà ce nom.
* `PUT /api/lists/:id/sections` — `{ "section_ids": [4, 3] }` range les catégories dans cet
  ordre ; celles qui ne sont pas nommées restent à la suite.
* `PUT /api/lists/:id/sections/:section` — `{ "name": "…" }` renomme la catégorie.
* `DELETE /api/lists/:id/sections/:section` — supprime la catégorie ; ses titres restent dans la
  liste, hors catégorie.
* `POST /api/lists/:id/request` — `{ "scope": "all"|"missing" }` demande au compagnon les titres
  d'une liste que le compte voit (droit `request_media`) : tous, ou seulement ceux que le serveur
  n'a pas. Rend `{ "requested", "already_requested", "available", "failed", "items": [{ "item_id",
  "media_type", "tmdb_id", "title", "outcome", "error" }] }` dans l'ordre de la liste ; `503` sans
  compagnon (ADR `2026-12-08-fytroz-demander-une-liste-d-un-coup`).
* `GET /api/list-people` — les autres comptes du serveur `[{ "id", "username", "avatar" }]`,
  ceux qu'on peut inviter (ADR-0127).
* `PUT /api/lists/:id/members/:user` — invite un compte à une liste `custom` du propriétaire,
  corps facultatif `{ "role": "editor"|"viewer" }` (`editor` sans corps) : `editor` y ajoute et
  retire des titres, `viewer` la voit seulement, même privée (ADR-0129, capacité
  `watch_list_member_roles`). Réinviter change le rôle. 50 invités par liste. Renvoie les invités
  `[{ "id", "username", "avatar", "role" }]`.
* `DELETE /api/lists/:id/members/:user` — le propriétaire retire un invité, ou l'invité quitte la
  liste.

Une liste porte aussi `can_edit` (le compte peut la remplir), `is_member` (il y est invité, à la
remplir ou à la voir) et `member_count` ; `GET /api/lists/:id` renvoie `members`.

Une liste se range par catégories (ADR `2026-12-06-fytroz-les-listes-se-rangent-par-categories`,
capacité `watch_list_sections`) : `GET /api/lists/:id` renvoie `sections` dans leur ordre
(`[{ "id", "name", "position" }]`), et chaque titre porte `section_id` (0 hors catégorie) et
`position`, sa place dans l'ordre choisi à la main (celui de l'ajout tant que personne n'y a
touché). Qui peut remplir la liste la range. Le prochain titre (`next_item`) suit cet ordre :
les catégories, puis les titres hors catégorie.

#### Ajouts groupés et assistant de liste

ADR `2026-12-07-fytroz-un-assistant-compose-une-liste`, capacité `list_assistant`. L'assistant
propose des titres, il n'écrit jamais dans une liste : c'est l'ajout groupé, appelé par l'app une
fois les titres cochés, qui écrit.

* `POST /api/lists/:id/batch` — ajoute plusieurs titres d'un coup, rangés par catégorie :
  `{ "sections": [{ "name": "Phase 1", "items": [{ "media_id": 12 }, { "tmdb_id": 1724,
  "media_type": "movie", "title": "…", "poster_path": "…", "release_date": "…" }] }] }` (200
  titres au plus ; `name` vide : hors catégorie). Une catégorie du même nom est réutilisée, sinon
  créée ; un titre déjà dans la liste n'est ni déplacé ni compté. Réponse
  `{ "item_ids": [41, 42], "section_ids": [7] }` : ce qui a été créé, et rien d'autre. Réservé à
  qui peut remplir la liste. Un titre accepte `season_number` ; avec `"replace_series": true`,
  une série entière déjà dans la liste en sort quand le lot range au moins une de ses saisons, et
  la réponse la nomme dans `replaced` (`[{ "media_type", "tmdb_id", "media_id", "title",
  "poster_path", "release_date", "section_id", "position" }]`).
* `POST /api/lists/:id/batch/undo` — le résultat de l'ajout, renvoyé tel quel : ses titres
  sortent, ses catégories aussi si elles sont restées vides, et les séries de `replaced`
  reviennent à leur place. Même droit.
* `GET /api/list-assistant` — `{ "available": true, "daily_limit": 20, "remaining": 17 }` : ce
  que le compte peut attendre de l'assistant. `available` est faux quand il est éteint, pas encore
  réglé (clé ou modèle absents chez un service qui en demande) ou fermé à ce compte.
* `POST /api/lists/:id/assistant` — `{ "messages": [{ "role": "user"|"assistant", "content":
  "…" }] }`, la conversation du plus ancien au plus récent, le dernier tour étant du compte (600
  caractères par demande, 12 tours relus). Réponse : `{ "reply", "sections": [{ "name",
  "titles": [{ "tmdb_id", "media_type": "movie"|"show", "title", "release_date", "poster_path",
  "media_id", "in_list" }] }], "context", "unresolved", "remaining" }`. Un titre peut porter
  `season_number` (une seule saison, vérifiée dans TMDB ; `media_id` ne vaut alors la fiche de la
  série que si le serveur a de ses épisodes) et `replaces_series` (la liste contient la série
  entière). Chaque titre a été
  retrouvé dans TMDB : `media_id` vaut 0 quand le serveur ne l'a pas, `in_list` dit qu'il est déjà
  dans la liste, `unresolved` compte les titres cités que TMDB ne connaît pas. `context` se
  renvoie tel quel comme tour `assistant` de la demande suivante. `403` si l'assistant n'est pas
  ouvert au compte ou si la liste ne se remplit pas par lui, `429` une fois la limite du jour
  atteinte, `503` sans clé TMDB, `424` quand aucun service d'IA n'a répondu : `error` nomme
  chaque service essayé, sa cause (clé, quota, modèle, délai, réseau, panne, demande refusée,
  réponse illisible) et le code HTTP et le message du fournisseur. La demande n'est alors pas
  comptée.
* `POST /api/assistant/recommendations` — l'assistant recommande quoi regarder (capacité
  `assistant_recommendations`). `{ "messages": [...], "server_only": false, "use_history": true }`,
  la conversation comme pour une liste. `use_history` joint à la consigne les derniers titres que
  le compte a terminés (40 au plus, sans date ni nom de compte) ; faux, rien de lui ne sort du
  serveur. `server_only` s'en tient à ce que le serveur a ; le modèle le comprend aussi d'une
  demande (« qui sont sur le serveur »). Réponse : `{ "reply", "titles": [{ "tmdb_id",
  "media_type", "title", "release_date", "poster_path", "media_id" }], "context", "server_only",
  "not_on_server", "unresolved", "remaining" }`, 30 titres au plus, du plus recommandé au moins
  recommandé. `server_only` dit que la réponse a été bornée au serveur : `titles` n'a alors que
  des titres qu'il a, et `not_on_server` compte ceux écartés pour cela. Mêmes comptes, même
  limite du jour et mêmes refus (`403`, `429`, `503`, `424`) que l'assistant de liste.
* `POST /api/collection/:id/assistant` — l'assistant ajoute ce qui entoure une saga (capacité
  `collections`, ADR `2026-12-30-fytroz-la-saga-dans-la-recherche`) : séries, films dérivés,
  documentaires. Sans corps. Réponse : `{ "extras": [{ "name", "titles" }], "remaining" }`,
  24 titres au plus. Le résultat est gardé pour tous les comptes et revient dans
  `GET /api/collection/:id` ; une réponse vide laisse en place les ajouts précédents. Mêmes
  comptes, même limite du jour et mêmes refus (`403`, `429`, `503`, `424`) que l'assistant de liste.
* `POST /api/collection/:id/request` (`request_media`, capacité `collection_request`, ADR
  `2026-12-30-fytroz-demander-une-saga-d-un-coup`) — `{ "scope": "films"|"all" }` demande au
  compagnon les titres de la saga que le serveur n'a pas : ses films, ou aussi les ajouts de
  l'assistant. Même réponse et mêmes refus que `POST /api/lists/:id/request`.
* `POST /api/settings/list-assistant/test` (`manage_settings`) — `{ "provider": "groq", "api_key":
  "…", "model": "…" }`, tous facultatifs : sans `api_key`, la clé enregistrée est essayée, et
  seulement chez le service pour lequel elle a été enregistrée. Réponse `{ "ok", "reason":
  "ok"|"no_key"|"invalid_key"|"quota"|"no_model"|"unreachable"|"needs_key"|"timeout"|"down"|"rejected"|"bad_answer",
  "message", "models": ["…"], "model", "detail", "saveable" }` : les modèles que le service sert
  avec cette clé, et celui que le serveur retient. `detail` : le code HTTP et le message du
  fournisseur, ou la cause réseau ; `unreachable` ne veut plus dire qu'un échec réseau. `saveable` :
  le test a échoué mais la clé est acceptée et le modèle existe (lenteur, panne, quota), les
  réglages peuvent s'enregistrer (ADR `2026-12-17-fytroz-l-assistant-dit-la-vraie-cause`). Délai :
  50 s. Pour `pollinations`, ni clé ni modèle : le test est une seule demande, `models` est
  vide, et `needs_key` dit que le service a fermé son accès sans clé. Le test compte dans les
  demandes du jour du service et met à jour son état en direct.
* `GET /api/settings/list-assistant/models?provider=gemini` (`manage_settings`) — les modèles que
  le service sert à sa clé enregistrée, sans demande au modèle (rien ne compte au quota). Même
  forme que le test : `ok`, `reason`, `message`, `models`, `model` (celui enregistré), `detail`.
* `GET /api/settings/list-assistant/status` (`manage_settings`) — l'état en direct des services,
  dans l'ordre du classement (ADR `2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services`) :
  `{ "enabled", "active": "groq", "services": [{ "provider", "state":
  "active"|"ready"|"resting"|"no_key"|"disabled", "reason":
  "quota"|"spacing"|"refused"|"model"|"timeout"|"down"|"unreachable", "retry_after_seconds",
  "requests_today", "answers_total", "models": [{ "model", "answers" }], "last_answer_at",
  "last_error", "last_error_detail", "last_error_at" }] }`. `answers_total` et `models` : les
  réponses depuis toujours, par modèle (migration 43). `last_error` : la cause du dernier échec
  depuis la dernière réponse (`no_key`, `invalid_key`, `needs_key`, `quota`, `model`, `timeout`,
  `network`, `down`, `rejected`, `bad_answer`, `unknown`), avec le code HTTP et le message du
  fournisseur dans `last_error_detail` ; en mémoire, effacé au redémarrage. Ne coûte aucune
  demande.

Réglages, dans `GET/PUT /api/settings` (`manage_settings`) : `list_assistant_enabled`,
`list_assistant_services`, le classement du meilleur au dernier recours. En lecture :
`[{ "provider", "enabled", "keyless", "api_key_set", "api_key_hint", "model" }]`, chaque service
connu une fois (`groq`, `gemini`, `openrouter`, `pollinations` par défaut). En écriture :
`[{ "provider", "enabled", "api_key", "clear_api_key", "model" }]`, dans le nouvel ordre ; un
champ absent garde sa valeur, un service absent suit dans son ordre d'avant. Chaque demande part
chez le premier service prêt qui ne se repose pas ; à son quota, le suivant prend le relais.
Puis `list_assistant_audience` (`all`, `admins` ou `picked`), `list_assistant_users` (les comptes
choisis) et `list_assistant_daily_limit` (1 à 500 demandes par personne et par jour, 20 par
défaut). Les champs d'avant le classement (`list_assistant_provider`, `list_assistant_api_key`,
`clear_list_assistant_api_key`, `list_assistant_model`) restent lus et rendus pour le premier
service prêt : écrits, ils règlent ce service et le font passer en tête. Seuls sortent du
serveur, vers le service choisi : la conversation, le nom de la liste, ses catégories et ses
titres.

---

### 📲 Envoyer sur un autre appareil

Authentifiées. On ne voit et on ne commande que les appareils de son compte (capacité `remote_control`).

* `GET /api/me/remote/devices` : les autres appareils, `{"devices": [{"id", "name", "client", "reachable", "other_profile", "playing"}]}`. `reachable` : l'app y est ouverte. `other_profile` : joignable, mais l'appareil affiche une autre personne qui garde ce compte dans son carnet (sans `playing`). `playing` : ce qu'il lit, ou absent.
  Avec `?children=1`, la liste continue par les appareils des enfants dont le compte est un parent, qui portent alors `"child": {"id", "username"}` ; les routes ci-dessous les acceptent aussi (ADR 2026-12-18-fytroz-un-parent-pilote-les-appareils-de-son-enfant).
* `GET /api/me/remote/devices/:id` : un seul appareil, pour la télécommande.
* `POST /api/me/remote/devices/:id/commands` : `{"action", "media_id", "position_seconds", "from_start", "delta_seconds", "track", "prompt", "accept"}`. Actions : `play` (`media_id`, `position_seconds`, `from_start`), `pause`, `resume`, `seek` (`position_seconds`), `stop` ; avec la capacité `remote_state` : `seek_by` (`delta_seconds`, ±600), `skip_intro`, `next_episode`, `previous_episode`, `set_audio` (`track`), `set_subtitle` (`track`, vide coupe), `answer` (`prompt` : `still_watching|language_gap|next_up`, `accept`). Les champs qu'une action n'utilise pas sont effacés. `204` ; `400` commande invalide ; `403` titre caché à l'enfant à qui est l'appareil ; `423` son temps d'écran est écoulé ; `404` appareil ou média inconnu ; `409` app fermée.
* `GET /api/me/remote/inbox?since=N&shown=0|1` : long-poll de 20 s de l'appareil visé, qui le rend joignable. `shown=0` : l'appareil écoute pour un compte de son carnet qu'il n'affiche pas (absent : il l'affiche). `{"commands": [{"seq", "action", "media_id", "position_seconds", "from_start", "delta_seconds", "track", "prompt", "accept", "from", "media"}]}`.
* `PUT /api/me/remote/state` (capacité `remote_state`) : l'appareil publie ce que son lecteur montre à ses télécommandes, à chaque changement. `{"playback": "idle|starting|playing|paused|buffering", "media": {"id", "title", "show_title", "season", "episode", "poster_url", "backdrop_url"}, "position_ms", "duration_ms", "rate", "skip_intro", "skip_recap" (le bouton saute le récap), "next_episode": {"id", "title"}, "previous_episode", "audio": [{"id", "label", "selected"}], "subtitles", "prompt", "prompt_seconds"}`. `204` ; `400` état invalide (32 Kio, 64 pistes, une choisie au plus).
* `GET /api/me/remote/devices/:id/state?since=V` : long-poll de 20 s de l'état suivant, ou d'un changement de présence ; sans `since`, réponse immédiate. `{"version", "reachable", "other_profile", "age_ms", "state"}`. La position avance de `age_ms` à `rate`. `state` est absent si l'appareil n'a rien publié ou affiche une autre personne.

---

### 🏠 2. Accueil & Progression

#### ➡️ Page d'Accueil (Dashboard)
* **Route :** `GET /api/home`
* **Rangées par bibliothèque :** la réponse porte aussi `libraries`, une entrée par bibliothèque qui contient quelque chose : `{"id", "name", "kind", "items": [...]}`, `items` étant ses derniers ajouts. `recent_movies` et `recent_shows` restent pour les apps plus anciennes (ADR-0058).
* **Réponse (JSON) :**
  ```json
  {
    "continue_watching": [
      {
        "id": 12,
        "type": "movie",
        "title": "Inception",
        "file_path": "/media/Films/Inception.mkv",
        "duration": 8880,
        "current_position_seconds": 1240,
        "is_finished": false,
        "created_at": "2026-06-15T14:00:00Z"
      }
    ],
    "recent_movies": [...],
    "recent_shows": [...]
  }
  ```
* **Suite d'une saga :** `continue_watching` porte aussi, avec `next_in_saga: true` et une position à 0, le
  film qui suit celui que le compte a terminé dans sa saga, pendant deux mois (ADR
  `2026-12-30-fytroz-la-suite-d-une-saga-dans-reprendre`).

#### ➡️ Suivre la progression en direct
* **Route :** `GET /api/progress/revision?since=<jeton>`
* **Note de fonctionnement :** rend un jeton opaque qui change dès que ce que le compte a regardé
  change (position envoyée par un autre appareil, média coché vu, entrée retirée de « Reprendre la
  lecture »). Le jeton se compare au précédent, rien d'autre.
  * Sans `since` : répond tout de suite avec le jeton courant.
  * Avec `since` (long-poll) : attend que le jeton s'en écarte, au plus 20 secondes, puis répond
    avec le jeton courant — inchangé si rien n'a bougé. L'accueil et les fiches gardent une telle
    requête ouverte tant qu'ils sont à l'écran et relisent leurs données quand elle rend un jeton
    neuf.
* **Réponse (JSON) :**
  ```json
  { "revision": "1284.37.2.2026-10-07 18:02:11" }
  ```

#### ➡️ Enregistrer la progression (Heartbeat du lecteur)
* **Route :** `POST /api/progress`
* **Note de fonctionnement :** Cet endpoint met à jour la position de lecture. Si le pourcentage de lecture atteint ou dépasse **90%**, le média est automatiquement marqué comme `is_finished = true` (vu) et retiré de "Reprendre la lecture". De plus, le serveur met à jour dynamiquement la durée totale du média reçue de l'application cliente pour éviter de l'analyser sur le serveur.
* **Corps (JSON) :**
  ```json
  {
    "media_id": 12,
    "current_position_seconds": 1240,
    "duration": 8880,
    "is_finished": false
  }
  ```
* **Rejeu d'une lecture hors ligne :** un client qui a regardé un média téléchargé sans réseau
  ajoute `"client_updated_at"` (RFC3339, date de la lecture, pas de l'envoi). Le serveur refuse
  alors d'écraser une progression plus récente venue d'un autre appareil, et répond avec l'état
  réellement stocké. Le champ est facultatif : un battement de coeur normal l'omet et vaut
  « maintenant ». Voir `docs/adr/0010-telechargements-hors-ligne.md`.
  ```json
  {
    "media_id": 12,
    "current_position_seconds": 1240,
    "duration": 8880,
    "is_finished": true,
    "client_updated_at": "2026-09-01T20:14:03Z"
  }
  ```

#### 🎚 Réglages de lecture du compte
Les préférences qui suivent la personne d'un appareil à l'autre (saut d'intro automatique, langue
audio par défaut). Les réglages liés au matériel restent sur l'appareil. Voir
`docs/adr/0043-reglages-de-lecture-lies-au-compte.md`.
* **Route :** `GET /api/me/playback-preferences`
* **Réponse (JSON) :** `updated_at` est vide tant que le compte n'a rien enregistré.
  ```json
  {
    "auto_skip_intro": true,
    "default_audio_lang": "fr",
    "still_watching_enabled": true,
    "still_watching_episodes": 3,
    "still_watching_from": 1320,
    "still_watching_until": 360,
    "updated_at": "2026-10-05 18:22:10"
  }
  ```
* **Route :** `PUT /api/me/playback-preferences`
* **Corps (JSON) :** partiel — un champ absent garde sa valeur. `default_audio_lang` est un code de
  deux ou trois lettres, ou `""` pour la piste par défaut du fichier (`400` sinon).
  `still_watching_enabled` vaut `false` tant qu'on ne l'a pas allumé.
  `still_watching_episodes` va de 1 à 10. `still_watching_from` et `still_watching_until` sont des
  minutes depuis minuit (0–1439, différentes, la plage peut passer minuit), ou `-1` toutes les deux
  pour toute la journée (`400` sinon). Voir `docs/adr/0045-vous-regardez-encore.md`.
  ```json
  { "auto_skip_intro": true }
  ```
* **Réponse (JSON) :** l'état stocké, au même format que le `GET`.

#### 🗣 Pistes retenues par série
La langue audio et le sous-titre choisis dans un épisode valent pour toute sa série, sur tous les
appareils du compte. Voir `docs/adr/0044-pistes-retenues-par-serie.md`.
* **Route :** `GET /api/episodes/:id/track-preferences` (`404` si le média n'est ni un épisode ni
  un film ; un film porte ses propres préférences, ADR-0096)
* **Réponse (JSON) :** `updated_at` est vide tant que rien n'a été choisi pour la série ;
  `subtitle.mode` vaut `""` (pas de choix), `"off"` ou `"on"` ; `await_audio_lang` est vide tant
  que le compte n'attend aucune langue pour cette série.
  ```json
  {
    "show_id": 42,
    "audio_lang": "en",
    "subtitle": { "mode": "on", "lang": "fr", "key": "fr", "forced": false, "image": false },
    "await_audio_lang": "",
    "updated_at": "2026-10-05 21:04:11"
  }
  ```
* **Route :** `PUT /api/episodes/:id/track-preferences`
* **Corps (JSON) :** partiel — `audio_lang`, `subtitle` et `await_audio_lang` sont indépendants
  (`400` si invalide). Choisir un `audio_lang` différent de la langue attendue lève l'attente.
  ```json
  { "subtitle": { "mode": "off" } }
  ```
* **Réponse (JSON) :** l'état stocké, au même format que le `GET`.

#### ⏳ Attendre sa langue
Une série suivie en VF dont l'épisode suivant n'existe encore qu'en VO. Voir
`docs/adr/0057-attendre-sa-langue.md`.
* `GET /api/episodes/:id/next` joint `episode_audio_langs` à `episode` : les langues audio de
  l'épisode suivant (`["ja", "fr"]`), celle de sa piste par défaut en tête. La clé est absente
  tant que le fichier n'a pas été sondé ou qu'aucune piste ne déclare sa langue.
* `PUT /api/episodes/:id/track-preferences` avec `{ "await_audio_lang": "fr" }` : le compte
  attend le français pour cette série ; `""` cesse d'attendre.
* Tant que l'épisode à reprendre n'a pas la langue attendue, la série n'apparaît plus dans
  `continue_watching` de `GET /api/home`. Elle y revient avec `has_new_episode: true` quand la
  piste arrive, même sur un fichier présent depuis longtemps — et même si la série n'a jamais
  été commencée.

---

### 📂 3. Navigation Bibliothèque

#### 🌐 Langue des fiches
Les titres et synopsis sont servis dans la langue que le client annonce par l'en-tête
`Accept-Language` (`fr` ou `en`, les langues de l'interface — ADR-0049). Sans en-tête, ou avec une
autre langue, la réponse reste dans la « langue des métadonnées » du serveur ; si l'en-tête liste
plusieurs langues, la première des deux l'emporte. Concerne l'accueil,
les listes de films, séries et épisodes, la reprise, l'épisode suivant, les fiches détaillées, les
personnes, les sagas et le catalogue des demandes. Un texte que TMDB n'a pas dans la langue
demandée reste dans celle du serveur.

#### 💬 Langue des messages
Le champ `error` des réponses JSON (et le `message` du test de liaison MediaHub) suit le même en-tête
`Accept-Language`, parmi les langues que le paquet `server/i18n` connaît (`fr`, `en`). Le serveur pose
`Content-Language` sur les réponses `/api/` pour dire dans quelle langue le corps est écrit. Sans
en-tête, ou avec une langue inconnue, les messages restent en français, quelle que soit la « langue
des métadonnées » (ADR-0138).

#### 📚 Bibliothèques
Une bibliothèque est un dossier du serveur, le nom que son administrateur lui donne et la façon de
le lire (`kind` : `movies`, un fichier est un film à identifier ; `shows`, des épisodes rangés par
série ; `other`, des vidéos présentées sous le nom de leur fichier, jamais identifiées).
Le serveur n'en impose aucune et n'en limite pas le nombre (ADR-0058). Il annonce la capacité
`libraries` sur `GET /api/ping`.

* **`GET /api/libraries`** (compte connecté) : `[{"id": 1, "name": "Animés", "kind": "shows", "path": "/media/Animes"}]`, par ordre de création. `path` n'est joint que pour `manage_settings`.
* **`GET /api/libraries/folders`** (`manage_settings`) : `{"root": "/media", "folders": [{"path": "/media/Films", "name": "Films", "kind": "movies"}]}`. Les sous-dossiers de `/media` (ou de `MEDIA_ROOT`) qu'aucune bibliothèque ne couvre encore, avec le type que leur nom suggère : films d'abord, puis séries, puis le reste. Un `/media` sans sous-dossier se propose lui-même ; absent, la liste est vide. L'app s'en sert pour préremplir une nouvelle bibliothèque (ADR-0155).
* **`GET /api/fs/browse?path=<chemin absolu>`** (`manage_settings`, ADR-0164) : l'explorateur de dossiers de l'assistant du premier lancement. Sans `path`, la racine (`/media` ou `MEDIA_ROOT`). Jamais au-dessus de la racine : `400` pour un `..` ou un chemin hors racine, `404` pour un dossier absent. Les liens symboliques de dossiers sont suivis, sous leur chemin de `/media`. Réponse : `{"root", "path", "parent": null|"…", "breadcrumb": [{"name", "path"}], "folders": [{"name", "path", "kind": "movies"|"shows"|"other", "covered", "video_count", "video_count_capped"}], "readable", "empty_root"}`. `covered` : une bibliothèque couvre déjà ce dossier ; `video_count` est borné (4 niveaux, 2 000 entrées, délai court) et `video_count_capped` dit qu'il a été coupé ; les dossiers cachés sont ignorés. `empty_root` : la racine est absente, illisible ou sans sous-dossier (le dossier de médias n'est pas monté). Contrat : `contract/fs_browse.json`.
* **`POST /api/libraries`** (`manage_settings`) : corps `{"name", "kind", "path"}`. `201` et la bibliothèque créée ; une analyse démarre. `400` si le nom est vide ou dépasse 40 caractères, si le type est inconnu, si le chemin n'est pas absolu ou n'est pas un dossier que le serveur voit ; `409` si le dossier est déjà celui d'une bibliothèque.
* **`PUT /api/libraries/:id`** (`manage_settings`) : corps `{"name", "path"}`. Le type ne se change pas. Changer le dossier retire du catalogue ce qui était indexé sous l'ancien et analyse le nouveau.
* **`DELETE /api/libraries/:id`** (`manage_settings`) : `204`. Retire la bibliothèque et ses titres du catalogue, avec leur progression. Les fichiers ne sont pas touchés.

#### 🧭 Assistant du premier lancement
Capacité `setup_wizard` sur `GET /api/ping` (ADR-0164).

* **`GET /api/setup/state`** (`manage_settings`) : `{"completed", "libraries": {"count", "done"}, "tmdb": {"done"}, "requests": {"done", "available"}}`. Les étapes se calculent depuis les données (une bibliothèque, une clé TMDB, un service de demandes réglé) ; `requests.available` vaut vrai quand une clé TMDB existe. Contrat : `contract/setup_state.json`.
* **`POST /api/setup/complete`** (`manage_settings`) : `204`. Pose le réglage `setup_completed`. Un serveur qui a déjà une bibliothèque l'a d'office (migration 32) : l'assistant ne se propose jamais à une installation existante.

#### ➡️ Liste des Films
* **Route :** `GET /api/movies`
* **Paramètre :** `library=ID` (optionnel) limite la liste à une bibliothèque ; sans lui, tout le serveur. `404` pour une bibliothèque inconnue.
* **Réponse (JSON) :** Liste des films avec la progression de l'utilisateur connecté sous chaque film (si commencée). `animation: true` marque un film du genre TMDB Animation (lu dans `media_genres`) ; absent sinon, et tant que ses genres n'ont pas été lus. L'app en tire son filtre Animation (ADR 2026-12-15-tsuky-filtre-animation).

#### ➡️ Liste des Séries
* **Route :** `GET /api/shows`
* **Paramètre :** `library=ID` (optionnel) : les séries dont au moins un épisode se trouve dans cette bibliothèque.
* **Réponse (JSON) :** Liste des séries TV indexées. `animation: true` marque une série du genre TMDB Animation, comme pour les films.

#### ➡️ Liste des Saisons d'une Série
* **Route :** `GET /api/shows/:id/seasons`
* **Réponse (JSON) :** Saisons présentes et saisons connues de TMDB mais absentes (`id` 0, `is_available` false). Chaque saison porte `request_status`, `can_request` et `episode_count` (total TMDB). Une saison présente mais incomplète annonce elle aussi l'état de sa demande MediaHub, et `can_request` true quand personne ne l'a demandée.

#### ➡️ Liste des Épisodes d'une Saison
* **Route :** `GET /api/seasons/:id/episodes`
* **Paramètre :** `missing=1` (optionnel) ajoute les épisodes annoncés par TMDB que le serveur n'a pas — à venir ou absents — avec `id` 0, `is_available` false et leur date de sortie dans `release_date`. Chaque épisode porte alors `is_available`.
* **Réponse (JSON) :** Liste complète des épisodes de la saison avec l'état de progression/lecture associé à chaque épisode pour l'utilisateur connecté.

---

### 🔄 4. Indexation & Scan

#### ➡️ Surveillance automatique
* **Comportement :** Le serveur surveille le dossier de chaque bibliothèque. Un fichier déposé (nouveau film, nouvel épisode) est indexé en quelques secondes, et un fichier supprimé est retiré, sans scan manuel. Seul le dossier modifié est scanné.
* **Configuration :** `LIBRARY_WATCH` (`true` par défaut) active les notifications du système de fichiers ; `LIBRARY_POLL_INTERVAL` (`5m` par défaut, `0` pour désactiver) règle la vérification périodique des dossiers, qui rattrape ce que les notifications ne voient pas sur un partage réseau. Détails : `docs/adr/0018-surveillance-de-la-mediatheque.md`.

#### ➡️ Lancer un scan de la bibliothèque
* **Route :** `POST /api/indexer/scan`
* **Comportement :** Lance un scan de dossiers asynchrone (en arrière-plan) et renvoie immédiatement un accusé de réception.
* **Réponse (JSON) :** `{"status": "success", "message": "Scan triggered in background"}`

#### ➡️ Récupérer l'état du scan
* **Route :** `GET /api/indexer/status`
* **Réponse (JSON) :** `{"is_scanning": true/false, …, "library_monitor": {"running": true, "notifications": true, "folders": 1234, "pending_folders": 0, "pending_files": 0, …}}`

#### 🖼 Choisir l'affiche d'un film ou d'une série
Exige `manage_library`. Détails : `docs/adr/0068-affiche-choisie-parmi-tmdb-et-fanart.md`.
* **Proposer :** `GET /api/media/:id/images/posters` → `{"current": "…", "locked": false, "fanart_enabled": true, "images": [{"url", "thumb_url", "source": "tmdb"|"fanart", "language", "width", "height", "rating", "votes"}]}`. Les affiches dans la langue de l'interface d'abord, puis sans texte, puis en anglais. Fanart.tv n'est interrogé que si une clé est réglée (`fanart_api_key` dans `PUT /api/settings`, ou `FANART_API_KEY`). Liste vide pour une fiche que TMDB n'a pas identifiée.
* **Choisir :** `PUT /api/media/:id/poster` avec `{"url": "…"}` (une adresse de `image.tmdb.org` ou `assets.fanart.tv`, sinon `400`) → la fiche à jour. L'affiche est protégée de l'enrichissement automatique ; les saisons et épisodes qui portaient l'ancienne affiche de la série suivent.
* **Revenir à l'affiche par défaut :** `DELETE /api/media/:id/poster` → la fiche à jour.

---

### 🎬 5. Lecture Vidéo (Direct Play)

* **Route :** `GET /stream?media_id=12&ticket=…`
* **Note importante :** Pas d'en-tête de session, parce que les lecteurs vidéo (ExoPlayer, mpv, AVPlayer) injectent mal les en-têtes personnalisés. L'accès passe par un ticket de lecture temporaire dans l'URL (`POST /api/playback/tickets`), voir `docs/playback-tickets.md`.
* **Comportement :** Émet des Range Requests. Supporte le streaming par morceaux, le multi-pistes, le chargement des sous-titres intégrés et les seeks fluides.

#### ➡️ Transcodage (HLS)
* **Configuration :**
  * `ONYX_DEV_LINE_KBPS` : **développement seulement.** Bride tous les flux vidéo (Direct Play et segments HLS) à ce débit, pour reproduire une ligne lente ; `0` démarre libre. Quand la variable est définie, `PUT /api/dev/line?kbps=N` (administrateur) change le débit pendant une lecture. Voir ADR-0056.
  * **Profil matériel.** Le serveur mesure sa machine et se règle seul : aucune variable n'est nécessaire, celles qui suivent sont des **forçages**, prioritaires sur la mesure. Au premier démarrage (puis à chaque changement de processeur, de quota, de circuit passé au conteneur, de FFmpeg, de version du serveur ou d'un forçage), il essaie libx264 et chaque encodeur du circuit, la chaîne VAAPI et les périphériques Vulkan, puis chiffre chaque étape (décodage, mise à l'échelle, tone mapping, encodage) en quelques secondes, en priorité basse et jamais pendant une session. Le résultat est écrit dans `capacity-profile.json`, à côté de la base : les démarrages suivants ne relancent aucun essai. Tant que la mesure n'a pas fini, le serveur se comporte comme avant elle. Ensuite, chaque session reçoit sa recette (encodeur, preset, chaîne de filtres, threads) : la meilleure image qui tient 1,5× la lecture, et, faute de marge, celle qui épargne la ressource la plus rare. Le journal dit `Streaming: profil matériel prêt …` puis, à chaque session, `HLS start: media N: recette …`. Supprimer le fichier relance la mesure. Voir l'ADR `2026-11-25-tsuky-profil-materiel-et-planificateur` et `docs/transcodage-adaptatif.md`.
  * `VIDEO_ENCODER` : force l'encodeur H.264. Non défini : la mesure choisit, session par session, entre libx264 et les encodeurs du circuit qui tournent. `libx264` garde le processeur ; `auto` prend le premier encodeur matériel qui encode réellement une image au démarrage (`h264_videotoolbox`, `h264_nvenc`, `h264_qsv`, `h264_vaapi`) ; un nom précis le force. Tout échec retombe sur `libx264` et le journal le dit, et libx264 reste le repli de ce que l'encodeur forcé ne sait pas faire (un Dolby Vision profil 5 avec `h264_vaapi`). Sous Docker, le circuit d'un processeur Intel ou AMD demande en plus `devices: - /dev/dri:/dev/dri`. Une carte NVIDIA demande le NVIDIA Container Toolkit sur l'hôte avec un pilote 570 ou plus récent, et `runtime: nvidia` dans le compose (`--runtime=nvidia` sur Unraid) : l'image amd64 de tous les tags (`latest`, `beta`…) embarque le FFmpeg de BtbN avec NVENC, et la mesure prend la carte sans variable. L'image arm64 (Alpine) n'a pas NVENC. Les tags `-nvidia` restent publiés, en alias de la même image. Voir ADR-0023, l'ADR `2026-11-27-fytroz-image-nvidia` et l'ADR `2026-12-08-fytroz-nvidia-dans-l-image-de-tout-le-monde`.
  * `VAAPI_DEVICE` : le nœud de rendu donné à VAAPI (`/dev/dri/renderD128` par défaut).
  * `VULKAN_DEVICE` : force le périphérique Vulkan de libplacebo (tone mapping Dolby Vision profil 5). Non défini : le serveur essaie chaque périphérique et garde le plus rapide, circuit vidéo ou rendu logiciel ; le journal dit `Streaming: libplacebo renders on …`. Un index ou un morceau de nom le force, `llvmpipe` revient au rendu logiciel. Voir l'ADR `2026-11-25-fytroz-libplacebo-prend-le-peripherique-vulkan-le-plus-rapide`.
  * `HARDWARE_FILTERS` : `off` force les filtres logiciels. Non défini : quand un encodeur VAAPI ou NVENC tourne et que l'essai a vu la chaîne fonctionner, le décodage et la mise à l'échelle peuvent rester sur le circuit vidéo, si la recette de la session la prend ; le journal dit `Streaming: hardware filters on (vaapi)` ou `(cuda)`, ou pourquoi ils sont restés logiciels. Une session qui meurt avec cette chaîne avant son premier segment la retire, aussi du profil. Voir l'ADR `2026-11-25-fytroz-la-chaine-vaapi-ne-ramene-plus-le-4k-en-memoire`.
  * `HARDWARE_TONEMAP` : `on` fait aussi le tone mapping d'une source HDR10 ou HLG sur la carte NVIDIA (libplacebo), si l'essai du démarrage le voit fonctionner ; le journal dit alors `Streaming: tone mapping on the device`. Désactivé par défaut : au banc il tient 3× et plus, mais les premières vraies sessions n'ont tenu que 0,7×, cause non trouvée. Sans lui, la chaîne matérielle garde le tone mapping zscale du processeur. Voir l'ADR `2026-11-27-fytroz-image-nvidia`.
  * **Budget et admission.** Une fois le profil prêt, le serveur ne compte plus des sessions mais ce qu'elles coûtent : chaque session réserve le coût prévu de sa recette sur chaque ressource (cœurs, décodeur, encodeur et calcul du circuit), son audio compris ; une recopie réserve presque rien ; une session en attente (`standby=1`) réserve aussi ; une session remplacée rend sa part dès qu'elle est gelée. Une nouvelle session est jugée contre ce qui reste, sans les sessions du même ticket qu'elle remplace. Si même la recette la moins chère ne tient pas 1,3× la lecture : en Auto (`auto=1`), le barreau descend jusqu'au plus haut qui tient ; sans `auto=1` (choix manuel, clients plus anciens), le barreau demandé est servi tel quel, avec un avertissement, tant qu'il suit la lecture (1×) ; en dessous, il descend comme l'Auto (ADR `2026-12-12-fytroz-une-lecture-ne-sature-plus-le-serveur`). `/start` ne répond 503 `server_busy` que si aucun barreau ne suivrait la lecture. Le journal dit `HLS start: media N: 1080p demandé, 720p-6m servi (degraded, …)`. Sur une petite machine (4 cœurs ou moins, sans circuit utilisable), une session ne publie que deux pistes audio, la choisie et la VO ; la passe de fond des aperçus attend qu'un cœur soit libre dans le budget. Voir l'ADR `2026-11-25-tsuky-budget-et-admission`.
  * **Rétroaction.** Chaque session rapporte au profil ce qu'elle a vraiment tenu : sa vitesse à plein régime (à la première pause du bridage, ou dès qu'elle passe 20 s sous 1×) et son temps CPU (à la fin). Une correction lissée par classe de recette (décodage, hauteur produite, tone mapping, encodeur) multiplie les coûts du banc, bornée entre ×0,5 et ×3 ; elle est écrite dans `capacity-profile.json` et repart de zéro à une remesure ou un changement de machine. Une session qui passe 20 s sous 1× rend aussi le fichier plus lourd pendant 20 minutes : la session suivante de ce fichier prend un preset plus rapide, puis, faute de mieux, un barreau plus bas (en manuel, seulement sous 1×). Une recette qui tue une session avant son premier segment (chaîne VAAPI, libplacebo sur le circuit, encodeur du circuit choisi par la mesure) est retirée pour tout le serveur, avec l'erreur de FFmpeg gardée dans le profil (`withdrawals`). Le journal dit `Session … sous la vitesse de lecture depuis 20s`, `Streaming: correction de …` et `Streaming: media N : … prochaines recettes comptent ×…`. Voir l'ADR `2026-11-25-tsuky-tenue-des-barreaux-et-retroaction`.
  * `MAX_TRANSCODES` : force le nombre maximal de sessions simultanées. Posé, il s'applique toujours, en plus du budget ; `0` retire la limite. Non défini : tant que le profil n'est pas prêt, la moitié des cœurs que le processus peut utiliser, quota `--cpus` Docker compris, au moins 4 ; ensuite, le budget seul. Au-delà, `/start` répond 503 `server_busy` avec `Retry-After`.
  * `HLS_DIR` : dossier de travail des sessions (par défaut `onyx-hls` dans le dossier temporaire du système). Les sessions laissées par un arrêt brutal y sont effacées au démarrage.
  * `HLS_MIN_FREE_MB` : espace libre minimal sur ce dossier pour ouvrir une session (`2048` par défaut, `0` pour désactiver). Pendant la lecture, l'avance d'une pause s'arrête sous une fois et demie ce seuil, et l'encodeur s'arrête sous le quart, jusqu'à ce que la lecture libère de la place.
  * `HLS_RETAIN_MINUTES` : ce qu'une session garde derrière la lecture quand le client sait rouvrir une session pour reculer plus loin (`30` par défaut). Les clients plus anciens gardent toute leur session, sauf quand la place manque.
* **Comportement :** une seule session par ticket de lecture. Celle que remplace une nouvelle session (saut, changement de qualité) est arrêtée trente secondes plus tard si le client ne l'a pas fait lui-même.
* **Ouvrir une session :** `GET /api/v1/stream/:id/start?ticket=…` (ticket de lecture).
  * **Paramètres :** `quality` (clé d'un barreau de `/tracks`, `720p` par défaut), `start` (secondes), `audio` (piste audio, le N de `0:a:N`), `burnsub` (sous-titre image à incruster, `-1` sinon), `standby=1` (session préparée, qui ne remplace la session lue qu'à son premier segment, ADR-0056), `purge=1` (le client sait rouvrir une session pour reculer), les capacités du client (`container`, `vcodec`, `acodec`, `channels`, `bitdepth`, `hdr`, `encode=hevc`, `progressive`, `h264bitdepth`), et **`auto=1`** : c'est l'Auto qui a choisi `quality`, et le serveur peut le descendre si sa machine ne le tient pas. Sans `auto=1`, le barreau demandé est servi tant qu'il suit la lecture. La capacité `transcode_capacity` de `/api/ping` dit que le serveur comprend `auto=1`.
  * **Réponse :** `session_id`, `master_url`, `duration`, `start_offset`, `quality` (le barreau **servi**), `requested_quality` (le barreau demandé, seulement s'il diffère), `capacity_warning` (`degraded` : un barreau plus bas est servi ; `too_heavy` : servi tel quel, le serveur prévoit qu'il ne tiendra pas 1,3× et la lecture peut saccader ; absent sinon), `audio_map`, `burned_subtitle`, `video_mode` (`copy` ou `encode`), `video_reason`, `container`, `retain_seconds`, `subtitles`, `standby`. Contrat : `contract/hls_start.json`.
  * **Refus :** `503` `{"error": "server_busy", "reason": "…"}` avec `Retry-After: 15` quand aucun barreau ne suivrait la lecture, ou au-delà de `MAX_TRANSCODES` ; `503` avec `Retry-After: 60` quand l'espace de travail a moins de `HLS_MIN_FREE_MB` libres.
* **Menu Qualité :** `GET /api/media/:id/tracks` rend, dans `qualities`, toute l'échelle de la source (rien au-dessus de sa résolution). Chaque barreau porte `fit`, sa tenue prévue sur ce serveur sous la charge du moment : `ok` (au moins 1,5× la lecture), `limite` (de 1 à 1,5×) ou `trop_lourd` (sous 1×, peut saccader). Un barreau que le client recopierait est `ok`. Aucun barreau n'est retiré. Les capacités du client (mêmes paramètres que `/start`) décident de la recopie ; sans elles, celles d'un client qui n'a rien déclaré. `fit` est absent tant que le profil matériel n'est pas prêt. Contrat : `contract/media_tracks.json`.
* **Santé d'une session :** `GET /api/v1/stream/:id/:session/health?ticket=…` rend `ahead_seconds` (avance de l'encodeur sur le dernier segment demandé), `speed` (sa vitesse rapportée à la lecture, 0 tant qu'elle n'est pas mesurable) et `suggested_quality`, le barreau que le serveur conseille d'ouvrir : plus bas quand la session est sous 1× depuis 20 s (le plus haut qui tient 1,3× sans elle) ; plus haut quand la marge est revenue depuis 30 s (le plus haut `ok`, au plus le barreau que l'Auto avait demandé avant d'être descendu) ; le barreau en cours quand une recette plus légère y tient. C'est une suggestion : l'Auto décide, un choix manuel n'en fait qu'un message. Absent quand il n'y a rien à suggérer ou sans profil. Contrat : `contract/hls_health.json`.

---

#### 📡 Lectures en cours

* **Le signal du lecteur :** `POST /api/playing` (compte connecté), réponse `204`. Il part au début (`"event": "start"`), à la fin (`"stop"`), à chaque pause, reprise, saut ou changement de vitesse, et au battement (`"progress"`, toutes les 5 s en lecture, 15 s en pause).
  ```json
  {
    "media_id": 12,
    "position_seconds": 75,
    "duration_seconds": 3515,
    "paused": false,
    "play_method": "direct",
    "quality": "",
    "event": "progress",
    "position_ms": 75250,
    "rate": 1.25,
    "beat_ms": 5000,
    "play_id": "9f3c1a7be04d52c6"
  }
  ```
  * `position_ms`, `rate`, `beat_ms` et `play_id` sont facultatifs : une app plus ancienne ne les envoie pas. `play_id` nomme le lecteur : pendant une minute, un signal de celui qu'un autre vient de remplacer sur le même appareil est ignoré. `rate` est le rythme de la position (0 en pause ou pendant que le lecteur remplit son tampon) ; `beat_ms`, le délai au bout duquel le lecteur redonnera signe de vie quoi qu'il arrive.
  * Le temps regardé se compte entre deux signaux, hors pause et hors chargement (`rate` nul), et ne dépend pas de leur nombre. La ligne d'historique se réécrit au plus toutes les 14 s, et tout de suite à un changement. Un `stop` ne ferme que la lecture de son propre média.
* **La liste :** `GET /api/admin/activity` (permission `manage_users`), tableau des lectures. Chacune porte `age_ms` (âge de son dernier signal, à l'horloge du serveur), `silent` (elle aurait dû se manifester depuis : son battement plus 7 s) et, si le lecteur annonce son avancée, `live` : `position_ms` (avancée à l'instant de la réponse), `rate`, et `jump`, qui change à chaque vrai saut arrière. Une lecture muette depuis 60 s quitte la liste.
* **En direct :** `GET /api/admin/activity/live?since=<révision>` (permission `manage_users`, capacité `activity_live`).
  * Sans `since` : répond tout de suite. Avec (long-poll) : attend qu'une lecture commence, s'arrête, se mette en pause, reprenne, saute, change de vitesse ou devienne muette, au plus `hold_ms` (10 s), puis répond la même révision. Un battement conforme à ce que le serveur attendait ne réveille personne.
  * Réponse : `{"revision": "…", "hold_ms": 10000, "sessions": [...]}`. Contrat : `contract/activity_live.json`. Voir `docs/adr/2026-12-01-fytroz-en-cours-de-lecture-vraiment-en-direct.md`.
  * `online` (capacité `presence`) : les apps ouvertes, avec `session_id` (celui de la lecture du même appareil), le compte, l'appareil, `is_local`, `is_current` et `open_ms`. Une arrivée ou un départ réveille aussi la requête.
* **Le journal des connexions :** `GET /api/admin/visits` (permission `manage_users`, capacité `presence`), de la plus récente à la plus ancienne. `limit` (20, 200 au plus), `before_id`, `user_id`. `new_session` : l'appareil venait de se connecter au compte ; `online` : il l'est encore. Contrat : `contract/app_visits.json`. Voir `docs/adr/2027-01-02-fytroz-qui-est-connecte-en-ce-moment.md`.

#### 🕘 L'historique des lectures

Permission `manage_users`. Capacité `history_details` pour les filtres autres que `user_id`, l'état de chaque lecture et les deux dernières routes.

* **La liste :** `GET /api/admin/history`, de la plus récente à la plus ancienne. Une lecture de moins de 30 s n'y figure que si elle a laissé une erreur.
  * Filtres, tous facultatifs et cumulables : `user_id`, `since` (RFC 3339 ; illisible, `400`), `device` (nom exact), `method` (`direct`, `direct_stream`, `transcode`, `local`), `q` (tous les mots, sans accents, dans le titre ou celui de la série), `issues=1` (erreur ou coupure). Pages : `limit` (50, 200 au plus) et `before_id`.
  * `has_error` et `buffering_events` disent comment la lecture s'est passée, même une fois son journal effacé ; `buffering_events` est absent quand rien n'a été mesuré. `active` : l'appareil lit encore. `show_id` et `media_id` sont absents quand le titre n'est plus dans la bibliothèque. `still_url` est la vignette de l'épisode.
* **Les filtres à proposer :** `GET /api/admin/history-filters`, mêmes paramètres : `{"devices": [...], "issues": 3}`. `devices` ignore l'appareil choisi.
* **Les chiffres d'un titre :** `GET /api/admin/history/:id/title` : `{"users": 3, "plays": 61, "watched_seconds": 28080}`, la série entière pour un épisode, tous comptes confondus. `404` si la lecture n'existe plus.
* Contrats : `contract/history.json`, `contract/history_filters.json`, `contract/history_title.json`. Voir `docs/adr/2027-01-02-fytroz-l-historique-en-fiche-et-liste.md`.

#### 🧾 Exporter les journaux de lecture

* **Route :** `GET /api/admin/playback-logs.zip` (permission `manage_users`).
* **Réponse :** `application/zip`, un fichier texte par lecture ayant un journal, du plus récent au plus ancien (500 au plus). Nom : `2026-10-30_01-36_Haikyu-S01E05_ChatMallow.txt` (date et heure de début, média, compte ; caractères interdits Windows retirés, titre tronqué à 50 caractères, `_2`, `_3`… en cas de doublon). Contenu : l'en-tête (média, compte · appareil · client, mode de lecture · date), les mesures, puis les lignes horodatées — le texte du bouton « Copier » de l'écran de journal.
* **Paramètres (tous facultatifs) :** `user_id` (compte), `history_id` (une seule lecture), `from` et `to` (`2026-10-30` ou RFC 3339 ; `to` en date inclut la journée), `tz_offset` (minutes à l'est d'UTC, pour les heures et les noms ; UTC par défaut). Une date illisible renvoie `400`.
* **Pourquoi pas `/api/admin/history/logs.zip` :** `:id` occupe déjà ce segment de `/api/admin/history/:id/logs`.
* **Essayer :** `curl -H "Authorization: Bearer <jeton admin>" -o journaux.zip "http://localhost:8080/api/admin/playback-logs.zip?tz_offset=120"`, ou, dans l'app, Réglages > Activité > Historique > menu ⋯ > « Télécharger tous les journaux ».

### 🔗 5 bis. Liens de partage publics

Un film, un épisode, une saison ou une série entière partagé par un lien qui s'ouvre sans compte,
dans un navigateur : `https://serveur/share#<code>`. Le code est dans le fragment, que le navigateur n'envoie jamais :
il ne finit dans aucun journal. Décisions détaillées : `docs/adr/0037-liens-de-partage-publics.md`.

Côté créateur (`share_media`) :

* `POST /api/shares` — corps `{"media_id": 42, "password": "", "single_use": true, "expires_in_hours": 168}`.
  `expires_in_hours` vaut `0` (sans échéance), `24`, `168` ou `720`. Répond `201` avec le lien et son
  `code`, rendu **cette fois seulement** : le serveur n'en garde que l'empreinte SHA-256.
  `media_id` est un film, un épisode, une saison ou une série (`media_type` dans la réponse) ;
  `404` s'il n'y a rien à lire, `400` pour `single_use` sur une saison ou une série.
* `GET /api/shares` — ses liens, avec leur `status` : `active`, `expired` ou `watched`, et leurs
  `viewers` (absent sans spectateur) : `[{"name", "media_id", "season_number", "episode_number",
  "position_seconds", "duration", "finished", "watched_at"}]`, le dernier média que chaque prénom a
  regardé par ce lien, du plus récent au moins récent (ADR-0066).
* `DELETE /api/shares/:id` — supprime le lien et coupe aussitôt les lectures qu'il a ouvertes.

Retirer `share_media` à un compte supprime ses liens.

Côté visiteur, sans compte — le code voyage dans le corps JSON :

* `GET /share` — l'app web, qui ouvre le lien en invité dans le lecteur Onyx.
* `POST /api/shared/info` `{"code", "viewer"}` — faut-il un mot de passe ; le média n'est décrit
  qu'une fois le mot de passe donné. `404` inconnu, `410` expiré ou vu, `409` réservé ailleurs.
  Pour une saison ou une série, `episodes` liste ce qui peut être lu :
  `[{"id", "season_id", "season_number", "episode_number", "title", "duration", "overview",
  "still_url", "release_date", "intro_start", "intro_end", "outro_start", "outro_end"}]`, et
  `details` porte la fiche de la série (comme `GET /api/media/:id/details`, sans rien du disque ni
  des titres similaires).
* `POST /api/shared/contents` `{"code", "password", "viewer"}` — la même description, une fois le
  mot de passe donné, sans rien délivrer : la liste des épisodes d'un lien protégé. Limité comme
  l'ouverture.
* `POST /api/shared/open` `{"code", "password", "viewer", "media_id"}` — délivre un ticket de
  lecture au nom du lien, et le jeton `viewer` du navigateur. Un lien à usage unique est réservé
  par ce navigateur. `media_id` choisit l'épisode d'une saison ou d'une série (`404` s'il n'en fait
  pas partie) ; il est inutile pour un film ou un épisode. Limité comme la connexion, par adresse
  et par lien.
* `POST /api/shared/renew` `{"code", "viewer", "ticket"}` — prolonge le ticket (toutes les 5 min).
* `POST /api/shared/progress` `{"code", "viewer", "ticket", "media_id", "position_seconds"}` — au
  seuil « vu » (90 %), un lien à usage unique est détruit (`{"consumed": true}`). Le navigateur qui
  l'a vu peut encore renouveler son ticket pendant une heure, le temps du générique.
* `POST /api/shared/tracks` `{"code", "viewer", "ticket", "media_id"}` — pistes audio et
  sous-titres, comme `GET /api/media/:id/tracks` ; exige un ticket vivant du lien. Comme pour
  `progress`, `media_id` nomme l'épisode lu dans une saison ou une série.
* `POST /api/shared/close` `{"code", "ticket"}` — révoque le ticket à la fermeture du lecteur.

Le ticket ouvre ensuite les routes habituelles (`/stream`, `/api/v1/stream/…`, sous-titres,
aperçus). Un lien tient au plus quatre lectures simultanées.

---

### 🔗 Serveurs liés & fédération (ADR-0017)

* `GET /api/peers/suggested` (authentifié) — liste les serveurs pairs mutuellement acceptés par les administrateurs (`[{"server_id", "name", "url"}]`) sans secret ni erreur interne, pour les proposer lors de l'ajout d'un serveur dans l'app.
* `GET /api/peers`, `POST /api/peers/:id/approve`, `PUT /api/peers/:id`, `DELETE /api/peers/:id` (`manage_settings`) — administration des paires entre serveurs.
* `GET /api/links`, `POST /api/links`, `POST /api/links/code`, `DELETE /api/links/:id` (authentifié) — liaison de comptes entre deux serveurs pour la transmission de progression.

---

### 📥 6. Téléchargement des applications clientes

* **Routes :** `GET /api/downloads` · `GET /api/downloads/:fichier`
* **Comportement :** Publie les applications installables (APK Android, DMG macOS, EXE et ZIP Windows, IPA iOS et Apple TV) **de la version du serveur** : celles de la GitHub Release `v<version>` (`server/releasedl`, ADR-0062). Un serveur en 1.2.0 propose les installeurs de la 1.2.0, pas ceux d'une version plus récente ni plus ancienne. Une image de `server.yml` (`main-<sha>`) n'a pas de Release : construite depuis `master`, elle propose la dernière version stable ; depuis `beta` ou une branche personnelle, l'installeur le plus récent de chaque plateforme, préversions comprises. Un binaire construit à la main (`dev`) propose la dernière stable. L'image Docker n'embarque aucun installeur. Un installeur est téléchargé depuis GitHub à la première demande, puis resservi depuis `release-cache/` (à côté de la base) ; les installeurs de la version précédente sont supprimés à la mise à jour. Le fichier est servi en `attachment` avec support des Range Requests (une reprise après coupure ne repart pas de zéro). L'APK et les IPA sont servis avec l'adresse de téléchargement glissée dedans (`server/installorigin`, ADR-0042) : l'app installée s'ouvre avec l'adresse du serveur préremplie. Le fichier servi fait donc quelques dizaines d'octets de plus que le `size` annoncé par la liste.
* **Réglages :** `RELEASE_REPO=off` coupe la source GitHub (serveur sans accès Internet) ; `RELEASE_REPO=<proprietaire>/<depot>` en désigne une autre. `DOWNLOADS_DIR` (par défaut `/app/downloads`) reste un dossier d'installeurs posés à la main sur la machine (volume) : un fichier qui s'y trouve l'emporte sur la Release pour sa plateforme. Aucune route ne permet d'y envoyer ni d'y supprimer un fichier : l'API n'expose plus que la lecture.
* **Publiques (sans authentification) :** c'est par là qu'un nouvel utilisateur récupère l'app avant d'avoir un compte, et un téléchargement navigateur ne peut pas porter d'en-tête `Authorization`.
* **Réponse (JSON) :** `{"artifacts": [{"platform": "macos", "label": "macOS", "file": "Onyx-1.0.0-macos.dmg", "url": "/api/downloads/Onyx-1.0.0-macos.dmg", "version": "1.0.0", "size": 43374616, "built_at": "2026-08-12T10:08:14Z", "direct_url": "https://github.com/Tsuky44/onyx/releases/download/v1.0.0/Onyx-1.0.0-macos.dmg"}]}`. `direct_url` n'existe que pour un fichier de la GitHub Release (absent pour un fichier posé dans `DOWNLOADS_DIR`) : c'est là que l'app va chercher sa mise à jour, le serveur ne servant que de secours.
* **Côté client :** la section « Applications » de l'écran Paramètres liste ce que le serveur propose. Elle disparaît d'elle-même si le serveur n'a aucun installeur à proposer (Release introuvable et rien dans le cache).

#### D'où viennent les fichiers

Le workflow `release.yml` construit les installeurs sur trois systèmes (Flutter ne cross-compile pas le desktop), les joint à la Release `v<version>` et publie l'image avec `--build-arg VERSION=<version>` : c'est cette version que le serveur annonce sur `/api/ping` et dont il cherche la Release. `publish-image.sh` / `.ps1` publient l'image seule ; elle n'aura d'installeurs à proposer que si la Release correspondante existe.
