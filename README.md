<div align="center">

<img src="brand/onyx-lockup.svg" alt="Onyx" width="360" />

### Votre cinéma privé. Léger, rapide, sans compromis.

Un serveur multimédia auto-hébergé et son application, pour regarder vos films et vos séries<br/>
sur tous vos écrans, depuis votre propre machine.

![Serveur Go](https://img.shields.io/badge/Serveur-Go-00ADD8?logo=go&logoColor=white)
![App Flutter](https://img.shields.io/badge/App-Flutter-02569B?logo=flutter&logoColor=white)
![SQLite](https://img.shields.io/badge/Base-SQLite-003B57?logo=sqlite&logoColor=white)
![Docker](https://img.shields.io/badge/D%C3%A9ploiement-Docker-2496ED?logo=docker&logoColor=white)
![Statut](https://img.shields.io/badge/Statut-B%C3%AAta-orange)
![Licence](https://img.shields.io/badge/Licence-PolyForm%20Noncommercial-blue)

[Présentation](#présentation) · [Fonctionnement](#comment-ça-fonctionne) · [Fonctionnalités](#fonctionnalités) · [Plateformes](#plateformes) · [Installation](#installation) · [Documentation](#documentation)

</div>

---

## Présentation

Onyx se compose de deux pièces :

- **Le serveur**, un binaire Go et une base SQLite, que vous installez là où sont vos fichiers : un NAS, un mini-PC, un serveur domestique. Il indexe vos dossiers, récupère les fiches et les affiches, gère les comptes et sert les vidéos.
- **L'application**, une seule base de code Flutter qui tourne sur ordinateur, téléphone, tablette, Android TV, Apple TV, navigateur et téléviseurs LG. Elle parcourt la bibliothèque et lit les vidéos.

Trois principes guident le projet :

| | |
|---|---|
| **Direct Play d'abord** | Le fichier est envoyé tel quel et décodé par l'appareil. Le serveur ne transcode que lorsque l'appareil ne sait pas lire le format. |
| **Léger** | Pas de runtime à installer, pas de base externe : le serveur vise moins de 20 Mo de RAM au repos et tourne aussi bien sur un petit NAS que sur une grosse machine. |
| **Vos données restent chez vous** | Aucun compte cloud, aucun service tiers obligatoire. Vos fichiers, votre serveur, vos comptes. |

---

## Comment ça fonctionne

```mermaid
flowchart LR
    subgraph Appareils
        A["App Onyx<br/>Windows · macOS · Android · iOS<br/>Android TV · Apple TV · Web · LG"]
    end

    subgraph Serveur["Serveur Onyx (Docker)"]
        S["API · indexeur · streaming<br/>Go · SQLite · FFmpeg"]
    end

    A -- "API REST (JSON)" --> S
    A -- "Vidéo (HTTP Range ou HLS)" --> S
    S --> D[("Vos dossiers<br/>films et séries")]
    S --> T["TMDB<br/>fiches et affiches"]
    S -. "optionnel" .-> R["Service de demandes<br/>MediaHub · Overseerr · Jellyseerr"]
    S -. "optionnel" .-> P["Autres serveurs Onyx"]
```

### 1. Indexation

Vous déclarez vos bibliothèques depuis l'assistant du premier lancement. Le serveur parcourt les dossiers, reconnaît films, séries, saisons et épisodes, analyse chaque fichier avec `ffprobe` (conteneur, codecs, pistes, HDR) et récupère fiches, affiches et distribution depuis TMDB. Les dossiers sont ensuite surveillés : un fichier ajouté apparaît sans relancer de scan.

### 2. Connexion

L'application se connecte au serveur avec un compte. Le premier compte créé devient propriétaire ; les autres arrivent par invitation, avec des permissions fines. Une télévision s'appaire en scannant un QR code avec son téléphone, sans taper de mot de passe.

### 3. Lecture

Au lancement d'une vidéo, l'application annonce ce qu'elle sait décoder. Le serveur compare avec le fichier et choisit le chemin le moins coûteux :

```mermaid
flowchart LR
    F["Fichier"] --> Q{"L'appareil lit<br/>le format ?"}
    Q -- "Oui" --> DP["Direct Play<br/>fichier servi tel quel"]
    Q -- "Vidéo oui,<br/>conteneur ou audio non" --> RM["Reconditionnement<br/>vidéo copiée, sans réencodage"]
    Q -- "Non" --> TC["Transcodage HLS<br/>matériel si disponible"]
```

- **Direct Play** : le fichier est servi en HTTP Range (`206 Partial Content`). Le saut dans la vidéo est immédiat et le processeur du serveur reste au repos.
- **Reconditionnement** : seule l'enveloppe ou la piste audio change, l'image n'est pas réencodée.
- **Transcodage** : FFmpeg produit un flux HLS selon une échelle de débits, par la carte graphique quand elle est disponible (NVENC, Quick Sync, VA-API, VideoToolbox), avec conversion HDR vers SDR si l'écran l'exige.

Pendant la lecture, l'application envoie régulièrement sa position. La reprise suit ainsi d'un appareil à l'autre, et la qualité automatique ne quitte le Direct Play que si la connexion mesurée ne suit plus.

---

## Fonctionnalités

### Lecture

- Direct Play prioritaire, transcodage de secours avec accélération matérielle.
- Un moteur de lecture adapté à chaque plateforme : mpv sous Windows, ExoPlayer sur Android, AetherEngine sur iPhone, iPad, Mac et Apple TV.
- Pistes audio et sous-titres (texte et image), retenues par film et par série.
- Saut d'intro, de récapitulatif et de générique ; enchaînement automatique des épisodes.
- Aperçus d'image sur la barre de lecture, image dans l'image, touches média du clavier.
- Downmix stéréo avec dialogues mis en avant, HDR et Dolby Vision.

### Bibliothèque

- Films et séries reconnus automatiquement, fiches et affiches TMDB, choix de l'affiche.
- Bibliothèques nommées, collections, plusieurs versions d'un même titre.
- Recherche globale, listes personnelles et listes partagées.
- Calendrier des prochaines sorties et notification des nouveaux épisodes.

### Partage et multi-utilisateurs

- Comptes sur invitation avec permissions, plusieurs profils sur un même appareil, profils protégés par code.
- **Regarder ensemble** : lecture, pause et déplacement synchronisés entre participants.
- Envoi d'une lecture vers un autre appareil du compte.
- Liens de partage publics pour faire voir un titre sans créer de compte.
- Demandes de médias, reliées à MediaHub, Overseerr ou Jellyseerr.

### Sur tous vos appareils

- Reprise de lecture synchronisée entre appareils, et entre serveurs Onyx liés.
- Téléchargements pour regarder hors ligne, avec réserve d'espace et respect du réseau mobile facturé.
- Interface pensée pour chaque format : souris et clavier, tactile, télécommande.
- Application en français et en anglais ; fiches dans la langue de l'interface.

### Administration

- Assistant de premier lancement : bibliothèques, clé TMDB et service de demandes, chacun testé sur place.
- Activité en direct : qui regarde quoi, en Direct Play ou en transcodage.
- Validation en deux étapes, HTTPS, durcissement de l'authentification.
- Les applications à installer sont proposées par le serveur lui-même, dans la version qui lui correspond.

---

## Plateformes

| Plateforme | Statut |
|---|---|
| Windows | ✅ Disponible, avec mise à jour automatique |
| macOS | ✅ Disponible |
| Android et Android TV | ✅ Disponible |
| iPhone et iPad | ✅ Disponible |
| Apple TV | ✅ Disponible |
| Navigateur web | ✅ Disponible, servi par le serveur |
| Téléviseurs LG (webOS 6 et après) | 🧪 Expérimental, installation en mode développeur ([guide](docs/webos.md)) |

---

## Installation

### Serveur

Prérequis : Docker et Docker Compose.

1. Récupérez [`docker-compose.yml`](docker-compose.yml).
2. Indiquez le dossier de vos médias à la place de `./media` (par défaut, Docker crée un dossier vide à côté du fichier).
3. Lancez le serveur :

```bash
docker compose up -d
```

4. Ouvrez `http://<adresse-du-serveur>:8080` et créez le premier compte, qui devient propriétaire. L'assistant guide la suite.

> **Installation depuis Internet.** Si le premier compte est créé depuis une autre machine que le réseau local, l'assistant demande un code d'installation, affiché dans le journal du serveur : `docker logs onyx-server`.

Le transcodage par carte NVIDIA, le HTTPS, `PUID`/`PGID` et les autres réglages sont décrits dans [`server/README.md`](server/README.md).

### Application

Une fois le serveur lancé, ses utilisateurs récupèrent l'application depuis **Paramètres → Applications**, ou depuis la page des [Releases GitHub](https://github.com/Tsuky44/player/releases). Sur Android et iOS, l'application installée depuis le serveur s'ouvre avec son adresse déjà remplie.

### Développement

```bash
cd app
```

```bash
flutter pub get
```

```bash
flutter run
```

---

## Structure du dépôt

| Dossier | Contenu |
|---|---|
| [`server/`](server/) | Serveur Go : API, indexeur, streaming, transcodage |
| [`app/`](app/) | Application Flutter multiplateforme |
| [`contract/`](contract/) | Contrat d'API vérifié des deux côtés, serveur et application |
| [`brand/`](brand/) | Logo, icônes, identité visuelle |
| [`docs/`](docs/) | Guides et décisions d'architecture |

---

## Documentation

- [`server/README.md`](server/README.md) : réglages du serveur et référence de l'API.
- [`docs/adr/`](docs/adr/) : les décisions d'architecture, une par fichier.
- [`docs/webos.md`](docs/webos.md) : installation sur téléviseur LG.
- [`docs/release-ci.md`](docs/release-ci.md) : construction et publication des versions.

---

## Contribuer

Rapports de bugs, idées et pull requests sont bienvenus. Avant d'ouvrir une pull request, lisez [CONTRIBUTING.md](CONTRIBUTING.md) : toute contribution suppose d'accepter l'[accord de contribution](CLA.md).

---

## Licence

**© 2026 Tsuky.** Onyx est distribué en **source disponible** sous licence [PolyForm Noncommercial 1.0.0](LICENSE).

L'usage non commercial est libre : lire le code, installer Onyx, le modifier et le partager, pour vous, votre famille et vos proches. Tout usage commercial (revente, hébergement payant, intégration dans un produit vendu) demande une licence écrite. Le nom « Onyx » et le logo ne sont pas couverts par la licence : une version modifiée doit être distribuée sous un autre nom.
