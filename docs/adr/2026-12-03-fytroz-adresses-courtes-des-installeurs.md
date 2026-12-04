# Les installeurs ont des adresses courtes : /apk, /exe, /zip, /dmg, /ipa, /tvos

- **Statut :** accepté. Testé (`server/handlers/downloads_shortcut_test.go`) et vérifié sur un serveur lancé en local.
- **Date :** 2026-12-03
- **Auteur :** fytroz
- **Portée :** `server/handlers/downloads_shortcut.go`, `server/main.go`.
- **Prolonge** l'[ADR-0042](0042-adresse-du-serveur-deduite-de-l-installeur.md) et
  l'[ADR-0062](0062-installeurs-pris-dans-la-release-de-la-version.md).

## Contexte

Les installeurs se téléchargent sans compte depuis `/api/downloads/<fichier>`, mais le nom du fichier
porte sa version (`Onyx-1.2.3-android.apk`) : on ne peut ni le dicter, ni le taper sur une TV, ni le
garder en lien. Le seul chemin était l'écran « Applications » de l'app.

## Décision

- **`/apk`, `/exe`, `/zip`, `/dmg`, `/ipa` et `/tvos`** désignent l'installeur du moment de leur
  plateforme (Android, Windows installeur, Windows portable, macOS, iOS, Apple TV), tel que
  `/api/downloads` le liste : dossier posé à la main d'abord, Release de la version sinon.
- **Publiques**, comme `/api/downloads` : c'est ainsi qu'on obtient l'app avant d'avoir un compte.
- **Une redirection `302`, pas les octets.** L'installeur reste servi par `/api/downloads/`, la seule
  adresse dont l'app tire le serveur (ADR-0042), et le navigateur l'enregistre sous son vrai nom.
- **`Location` relative** (`api/downloads/…`, sans `/` de tête) : derrière un reverse proxy monté sur
  un sous-chemin, le navigateur la résout sous ce sous-chemin.
- **`Cache-Control: no-store`** : le fichier visé change à chaque version.
- **Sans installeur pour la plateforme, `404`**, jamais un renvoi vers une autre.

## Conséquences

- Ces six chemins à la racine ne peuvent plus être des routes de l'app web.
- `HEAD` suit la même redirection : rien n'est tiré de GitHub avant le `GET` sur le fichier (ADR-0062).

## Alternatives écartées

- **Servir le fichier directement sur `/apk`** : l'EXE téléchargé noterait `HostUrl=…/exe`, que l'app
  ne reconnaît pas comme un serveur Onyx, et l'écran de connexion perdrait l'adresse préremplie.
