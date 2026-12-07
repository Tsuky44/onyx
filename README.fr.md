<div align="center">

<picture>
  <img src=".github/assets/hero-banner-fr.svg" alt="Onyx — Votre cinéma privé" width="100%" />
</picture>

<br/>

[![Discord](https://img.shields.io/badge/Discord-Rejoindre%20la%20communaut%C3%A9-5865F2?style=flat-square&logo=discord&logoColor=white)](https://discord.gg/27e498duuy)
[![Dernière version](https://img.shields.io/github/v/release/Tsuky44/onyx?style=flat-square&label=Version&color=adc6ff)](https://github.com/Tsuky44/onyx/releases)
[![Serveur : Go](https://img.shields.io/badge/Serveur-Go%20%2B%20SQLite-00ADD8?style=flat-square&logo=go&logoColor=white)](#comment-ça-fonctionne)
[![Client : Flutter](https://img.shields.io/badge/Client-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white)](#plateformes)
[![Docker](https://img.shields.io/badge/D%C3%A9ploiement-Docker-2496ED?style=flat-square&logo=docker&logoColor=white)](#installation-rapide)
[![Licence](https://img.shields.io/badge/Licence-PolyForm%20Noncommercial-3a3f45?style=flat-square)](LICENSE)

<p>
  <a href="README.md">English</a> · <strong>Français</strong>
</p>

<p>
  <a href="#pourquoi-onyx">Pourquoi Onyx</a> ·
  <a href="#comment-ça-fonctionne">Fonctionnement</a> ·
  <a href="#demandes-de-médias">Demandes</a> ·
  <a href="#plateformes">Plateformes</a> ·
  <a href="#installation-rapide">Installation</a> ·
  <a href="#communauté--retours">Discord &amp; Retours</a> ·
  <a href="#licence">Licence</a>
</p>

</div>

---

**Onyx** est un serveur multimédia auto-hébergé et son application native, conçus pour regarder votre bibliothèque personnelle de films et de séries sur tous vos écrans avec un minimum de charge serveur.

<div align="center">
  <img src=".github/assets/ui-showcase-fr.png" alt="Interface desktop et lecteur vidéo Onyx" width="100%" />
</div>

## Pourquoi Onyx

- **Plus léger côté serveur que Plex et Jellyfin** — Le serveur est un simple binaire Go adossé à SQLite, sans runtime lourd ni base de données externe à administrer. Il reste discret sur un NAS, un mini-PC ou un serveur domestique.
- **Direct Play d'abord** — Les fichiers sont servis tels quels en HTTP Range et décodés nativement par chaque appareil (`mpv` sous Windows, `ExoPlayer` sur Android, `AetherEngine` sur les appareils Apple). Le reconditionnement ou le transcodage matériel n'intervient qu'en dernier recours.
- **Une seule application cohérente** — Ordinateur, mobile, TV et navigateur partagent la même interface, la reprise synchronisée et une navigation adaptée à chaque support (souris/clavier, tactile ou télécommande).
- **Privé par défaut** — Aucun compte cloud, aucune télémétrie, aucun service tiers obligatoire. Vos fichiers, votre serveur, vos comptes.

---

## Comment ça fonctionne

<div align="center">
  <img src=".github/assets/architecture-fr.svg" alt="Architecture et pipeline de lecture Onyx" width="100%" />
</div>

1. **Indexation** — Indiquez vos dossiers de films et séries dans l'assistant du premier lancement. Onyx analyse les flux avec `ffprobe`, récupère les fiches et affiches TMDB et surveille automatiquement les nouveaux fichiers.
2. **Connexion** — Le premier compte créé devient propriétaire ; vos proches rejoignent le serveur sur invitation. Une TV s'appaire simplement en scannant un QR code depuis votre téléphone.
3. **Lecture** — L'application annonce ce qu'elle sait décoder et le serveur choisit le chemin le plus léger : **Direct Play**, **Reconditionnement** (vidéo intacte) ou **Transcodage HLS matériel** (NVENC, Quick Sync, VA-API, VideoToolbox).

---

## Essentiel des fonctionnalités

- **Lecture** : Direct Play prioritaire, transcodage matériel de secours, gestion HDR/Dolby Vision, mémorisation des pistes audio et sous-titres, saut d'intro/générique et enchaînement automatique des épisodes.
- **Bibliothèque** : Reconnaissance automatique films/séries, métadonnées TMDB, collections, versions multiples d'un même titre et recherche globale.
- **Partage & multi-appareils** : Comptes sur invitation avec permissions, reprise synchronisée entre appareils, Regarder ensemble et téléchargements hors ligne.
- **Administration** : Assistant de premier lancement guidé, activité de lecture en direct, 2FA/HTTPS optionnels et distribution intégrée des installeurs clients depuis le serveur.

---

## Demandes de médias

Onyx intègre un onglet **Demandes** optionnel directement dans l'application (ordinateur, mobile et TV) pour permettre aux utilisateurs autorisés de parcourir les tendances, rechercher des films ou séries manquants et suivre leur disponibilité sans quitter Onyx. L'onglet reste masqué tant qu'aucun service n'est connecté.

- **Jellyseerr & Overseerr** — Connectez directement votre instance **Jellyseerr** (écosystème Jellyfin/Emby) ou **Overseerr** avec son URL et sa clé API depuis l'assistant ou les paramètres du serveur. Onyx associe automatiquement les demandes au compte utilisateur correspondant.
- **MediaHub *(en phase de test)*** — **MediaHub** est le compagnon de gestion de médiathèque et de demandes conçu sur mesure pour s'intégrer avec Onyx, avec suivi d'avancement et notifications d'import en direct dans l'application. MediaHub est actuellement en **phase de test privé** : pour y avoir accès, [faites-en la demande sur le Discord Onyx](https://discord.gg/27e498duuy).

---

## Plateformes

| Plateforme | Moteur | Disponibilité |
|---|---|---|
| **Windows** | mpv | ✅ Installeur & ZIP portable (avec mise à jour automatique) |
| **macOS** | AetherEngine | ✅ Disponible en `.dmg` |
| **Android et Android TV** | ExoPlayer | ✅ APK direct · 🧪 Bêta fermée Google Play |
| **iOS et iPadOS** | AetherEngine | ✅ Disponible sur l'App Store |
| **Apple TV (tvOS)** | AetherEngine | ✅ Disponible sur l'App Store |
| **Web** | Navigateur | ✅ Disponible (servi directement par le serveur) |
| **Téléviseurs LG (webOS 6+)** | Lanceur web | 🧪 Expérimental ([guide d'installation](docs/webos.md)) |

> **Recherche de testeurs Android :** Onyx est actuellement en phase de test fermé avant sa publication sur le Google Play Store. Si vous souhaitez participer au test via Google Play, [rejoignez le Discord](https://discord.gg/27e498duuy) pour demander à intégrer la bêta fermée — sinon l'APK est disponible directement depuis votre serveur ou les [Releases GitHub](https://github.com/Tsuky44/onyx/releases).

---

## Installation rapide

### 1. Lancer le serveur (Docker Compose)

Prérequis : Docker et Docker Compose.

1. Récupérez [`docker-compose.yml`](docker-compose.yml).
2. Remplacez `./media` par le chemin de votre dossier de médias.
3. Lancez le conteneur :

```bash
docker compose up -d
```

4. Ouvrez `http://<adresse-du-serveur>:8080` et créez le premier compte (propriétaire). L'assistant guide ensuite l'ajout des bibliothèques et de la clé TMDB.

> **Installation depuis Internet ?** Si le compte propriétaire est créé hors réseau local, l'assistant demande un code d'installation affiché dans les journaux : `docker logs onyx-server`.

Pour le transcodage NVIDIA, `/dev/dri` (Intel/AMD), `PUID`/`PGID`, HTTPS et le proxy inverse, consultez [`server/README.md`](server/README.md).

### 2. Installer l'application

Une fois le serveur lancé, récupérez l'application directement depuis **Paramètres → Applications**, ou sur la page des [Releases GitHub](https://github.com/Tsuky44/onyx/releases).

> **Note bêta :** Les installeurs desktop ne sont pas encore signés par des certificats payants Apple/Windows. Sur macOS, si Gatekeeper bloque l'ouverture, lancez `xattr -cr /Applications/Onyx.app`. Sur Windows, cliquez sur **Informations complémentaires → Exécuter quand même**.

---

## Communauté & Retours

Onyx est actuellement en **bêta** : vos retours de test sont précieux pour faire évoluer le projet.

- **Discord** : [Rejoindre le serveur Discord Onyx](https://discord.gg/27e498duuy) pour l'entraide, vos retours et les annonces de versions.
- **Bugs & problèmes de lecture** : Ouvrez une issue sur [GitHub Issues](https://github.com/Tsuky44/onyx/issues) via les modèles dédiés.
- **Idées & questions** : Lancez un sujet dans [GitHub Discussions](https://github.com/Tsuky44/onyx/discussions).

---

## Contribuer

Les rapports de bugs, idées et pull requests sont les bienvenus. Lisez [CONTRIBUTING.md](CONTRIBUTING.md) avant d'ouvrir une PR (toute contribution demande d'accepter l'[accord de contribution](CLA.md)).

---

## Licence

**© 2026 Tsuky.** Onyx est distribué en **source disponible** sous licence [PolyForm Noncommercial 1.0.0](LICENSE).

L'usage personnel et non commercial est entièrement libre : vous pouvez lire le code, auto-héberger Onyx pour vous, votre famille et vos proches, le modifier et le partager. Tout usage commercial demande une licence écrite. Le nom **Onyx** et le logo ne sont pas couverts par la licence ; toute version modifiée doit utiliser un autre nom et une autre identité visuelle.
