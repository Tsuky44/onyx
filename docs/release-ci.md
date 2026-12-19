# Publier une version (GitHub Actions)

`.github/workflows/release.yml` produit, en un seul run :

- `Onyx-<version>-android.apk`
- un App Bundle pour Google Play (artefact `store-android` du run, build `STORE_BUILD` — voir
  l'ADR-0046 ; il ne va ni dans la Release ni sur `/api/downloads`)
- `Onyx-<version>-macos.dmg`
- `Onyx-<version>-windows.exe` + `-windows-portable.zip`
- `Onyx-<version>-ios.ipa` (non signé, pour sideloading)
- `Onyx-<version>-tvos.ipa` (Apple TV, non signé — voir l'ADR-0028 ; job en
  `continue-on-error`, une Release peut partir sans lui)
- `Onyx-<version>-webos.ipk` (lanceur des téléviseurs LG, non signé, pour le mode
  développeur — voir l'ADR-0076 et [`docs/webos.md`](webos.md) ; il est joint à la Release
  mais n'apparaît pas sur `/api/downloads`, qui ne connaît pas l'extension `.ipk`)
- le bundle Flutter Web, embarqué dans le binaire Go
- l'image `ghcr.io/tsuky44/onyx-server` taguée `latest`, `v<version>`, `v<majeur.mineur>`
- une GitHub Release portant tous les installateurs

Les installateurs ne sont plus embarqués dans l'image (ADR-0062) : ils ne vivent
que dans la GitHub Release. Un serveur d'une version donnée (`--build-arg
VERSION`, annoncée sur `/api/ping`) télécharge ceux de la Release `v<version>`
à la première demande (`server/releasedl`) ; ils apparaissent dans
**Paramètres → Applications** sans aucune déclaration supplémentaire.

Une image de `server.yml` n'a pas de Release à elle. Depuis `master`, elle propose
la dernière version stable. Depuis `beta` ou une branche personnelle, elle propose
l'installateur le plus récent de chaque plateforme, préversions comprises : les
apps reliées à un serveur de test reçoivent donc les versions de test.

## Déclencher

**Actions → Release → Run workflow**, puis choisir le niveau :

| Niveau | Usage | Dernier tag `v1.0.34` → |
|---|---|---|
| `test` (défaut) · `x.y.Z` | Version légère pour tester, depuis `beta` ou une branche personnelle | `v1.0.35` |
| `prod` · `x.Y.0` | Mise en production validée, depuis `master` uniquement | `v1.1.0` |
| `major` · `X.0.0` | Changement structurel profond de l'application, depuis `master` uniquement | `v2.0.0` |

Le niveau est verrouillé par la branche choisie dans le formulaire : depuis `master`,
seuls `prod` et `major` sont acceptés ; depuis `beta` ou une branche personnelle, seul
`test` l'est. Le workflow échoue tout de suite avec un message clair sinon.

La version est calculée à partir de la plus haute version déjà sortie (tri
sémantique), et le tag est créé par la GitHub Release sur le commit construit :
plus besoin de retenir le dernier numéro ni de pousser un tag à la main. Le
champ **version** permet de forcer un numéro précis ; il est refusé si le tag
existe déjà.

« Déjà sortie » compte deux sortes de tags (`scripts/ci/resolve-version.sh`) :
`vX.Y.Z`, une publication globale, et `build/<plateforme>/X.Y.Z`, une plateforme
publiée seule depuis (l'Apple TV, voir plus bas). Dernier tag `v1.2.0` et Apple
TV sortie seule en `1.2.1` : la publication suivante est la `1.2.2`, et toutes
les plateformes s'y alignent. Sans plateforme sortie seule, rien ne change : la
version part du dernier tag.

Depuis un terminal, avec la CLI GitHub :

```bash
gh workflow run release.yml -f bump=test
```

### Ne reconstruire que certaines plateformes

Le formulaire **Run workflow** propose une case par plateforme (Android, Windows, macOS,
iOS, Apple TV, LG webOS), toutes cochées par défaut. Un correctif qui ne touche que LG se
publie en décochant les autres : les postes Windows, Android, etc. ne se voient proposer
aucune mise à jour.

Une plateforme décochée n'est pas absente de la Release : le job `publish` reprend
l'installateur de la Release la plus récente qui l'a, **sans le renommer**. La Release
`v1.0.41` porte alors `Onyx-1.0.40-android.apk`. Le serveur lit la version dans le nom
du fichier (`/api/downloads`), et l'app la compare à la sienne : une app Android en
1.0.40 reste à jour. Le ZIP Windows garde sa signature, liée à sa propre version
(ADR-0030). Les fichiers repris sont listés dans le résumé du run et dans la description
de la Release.

Ce qui est toujours reconstruit, quelles que soient les cases : les tests, le bundle web,
l'image Docker et la Release. Le serveur et l'app web (donc les téléviseurs LG, qui
ouvrent l'app web du serveur, ADR-0076) sont à la nouvelle version. C'est aussi l'image
qui fait arriver les installateurs : un serveur ne propose que ceux de la Release de sa
version (ADR-0062), donc sans nouvelle image, aucune mise à jour n'atteindrait les
clients.

Le même mécanisme rattrape un échec Apple TV (job en `continue-on-error`) : l'IPA
précédent est repris au lieu de disparaître de la Release. Le build Play (App Bundle) et
les envois TestFlight suivent la case de leur plateforme.

```bash
gh workflow run release.yml -f bump=test -f android=false -f windows=false -f macos=false -f ios=false -f tvos=false
```

Un tag poussé (`git push origin v1.0.1`) n'a pas de cases : il reconstruit tout.

Une seule plateforme en échec (hors Apple TV) arrête toute la publication. Quand c'est une
panne de téléchargement, **Re-run failed jobs** sur la page du run ne reconstruit que ce qui
a échoué, puis publie. Le NDK Android, lui, est téléchargé avant le build, avec quatre
tentatives (`scripts/ci/install-ndk.sh`).

## Apple TV seul, sans toucher au serveur

`.github/workflows/tvos.yml` construit l'app Apple TV et l'envoie sur TestFlight, rien
d'autre : ni image Docker, ni tag de version, ni Release. Les serveurs ne se mettent pas
à jour. Le numéro de build est l'horodatage UTC du lancement.

La version se calcule seule : la première fois après une publication globale, une
version au-dessus de son tag (`v1.2.0` → `1.2.1`) ; ensuite la même, tant qu'aucune
publication globale n'est passée. Jamais celle du dernier tag : App Store Connect ferme
une version dès qu'elle est approuvée et refuse alors tout nouveau build. Une fois
l'envoi réussi, le workflow note la version par un tag `build/tvos/X.Y.Z`, que
`release.yml` lit pour partir au-dessus.

```bash
gh workflow run tvos.yml --ref ma-branche          # fichier présent sur la branche par défaut
git tag tvos-20261113-1 && git push origin tvos-20261113-1   # sinon, depuis n'importe quel commit
git push origin HEAD:refs/heads/tvos-release/20261113        # ou une branche de déclenchement, à supprimer après
```

Pousser un tag reste possible :

```bash
git tag v1.0.1 && git push origin v1.0.1
```

`app/pubspec.yaml` n'a pas à être modifié : la CI passe `--build-name` (la
version) et `--build-number` (le numéro du run, toujours croissant) à Flutter.
Après une Release lancée depuis l'UI, `git fetch --tags` récupère le tag en
local.

Si un seul job échoue (toolchain Windows capricieuse, par exemple), relancer ce
job depuis l'UI : les autres artefacts sont conservés le temps du run.

## Rapport avec `publish-image.sh`

Le script local ne publie plus que l'image : sans la Release `v<version>`, le
serveur n'a aucun installeur à proposer. Pour une version complète, lancer le
workflow.

## Secrets à configurer

### Signature des mises à jour Windows (indispensable)

Les postes Windows se mettent à jour à partir du ZIP portable, que
`onyx-updater.exe` n'applique que s'il est signé par la clé dont la moitié
publique est compilée dans l'exe (`app/windows/updater/update_public_key.h`,
voir l'ADR-0030). Sans ce secret, le workflow émet un avertissement et publie un
ZIP non signé : les installations existantes le refusent et restent sur leur
version.

| Secret | Valeur |
|---|---|
| `ONYX_UPDATE_SIGNING_KEY` | contenu du fichier produit par `scripts/sign-windows-update.ps1 -NewKey` (clé privée PKCS#8 en base64) |

À conserver hors du dépôt, comme le keystore Android. La perdre oblige à générer
une nouvelle clé, et les versions déjà installées refuseront alors toute mise à
jour signée par elle : il faudra les réinstaller une fois. Pour signer un build
local, poser la même valeur dans la variable d'environnement
`ONYX_UPDATE_SIGNING_KEY` avant `scripts/build-releases.ps1`.

La même clé signe le DMG macOS (`scripts/sign-macos-update.sh`, ADR-0079) : la
signature est rangée dans le DMG, à côté de l'app, et l'app installée la
vérifie avant de se remplacer. Une rotation de la clé change aussi la clé
publique de `app/lib/services/macos_update_signature_io.dart` ; un test vérifie
que les deux restent la même.

### Signature Android (recommandé)

Sans ces secrets le workflow n'échoue pas : il émet un avertissement et signe
l'APK avec une clé de debug. Cet APK s'installe, mais **ne pourra pas mettre à
jour** une version précédente — les runners étant jetables, la clé de debug
change à chaque run, et Android refuse un remplacement signé d'une autre clé.

Générer la clé une fois, et la conserver précieusement : la perdre signifie que
plus aucune mise à jour ne pourra jamais atteindre les installations existantes.

```bash
keytool -genkey -v -keystore onyx-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias onyx
```

Puis, dans **Settings → Secrets and variables → Actions** :

| Secret | Valeur |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `base64 -i onyx-release.jks \| pbcopy` |
| `ANDROID_KEYSTORE_PASSWORD` | mot de passe du keystore |
| `ANDROID_KEY_ALIAS` | `onyx` |
| `ANDROID_KEY_PASSWORD` | mot de passe de la clé |

Pour un build local signé de la même façon, poser `onyx-release.jks` dans
`app/android/` et créer `app/android/key.properties` (tous deux ignorés par
git) :

```properties
storeFile=onyx-release.jks
storePassword=...
keyAlias=onyx
keyPassword=...
```

### Signature du moteur Apple TV (ITMS-91065)

Apple classe `Flutter.framework` parmi les SDK tiers exigeant une signature
d'origine présente sur `Flutter.xcframework` **avant** `xcodebuild archive`.
Sur iOS, le SDK officiel livre un moteur déjà signé par Google. Sur Apple TV,
`flutter-tvos` (≥ 3.50) distribue son moteur sans signature et le signe sur la
machine de build avec le certificat `Apple Distribution` du trousseau
(`scripts/ci/apple-signing-keychain.sh`). Sans ces secrets, l'IPA non signé
reste généré dans `release.yml`, mais une soumission App Store Connect /
TestFlight externe est rejetée par Apple avec `ITMS-91065` (et `tvos.yml`
échoue dès le démarrage).

| Secret | Valeur |
|---|---|
| `APPLE_DISTRIBUTION_CERT_P12` | certificat `Apple Distribution` + clé privée au format `.p12`, encodé en base64 |
| `APPLE_DISTRIBUTION_CERT_PASSWORD` | mot de passe du fichier `.p12` |

Les profils de provisionnement n'ont pas à être ajoutés en secret : l'export
TestFlight (`scripts/ci/testflight-upload.sh`) continue de passer par la clé API
App Store Connect (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`).

### ghcr.io

Rien à faire. Le `GITHUB_TOKEN` du run suffit grâce à `permissions: packages:
write` — pas de PAT à créer, contrairement au script local.

## Limites connues

- **DMG non signé / non notarisé.** Gatekeeper bloque au premier lancement
  (clic droit → Ouvrir pour contourner). La notarisation exige un compte Apple
  Developer à 99 $/an. Même situation qu'avec le script local.
- **DMG arm64.** `macos-latest` est un runner Apple Silicon. Les Mac Intel ne
  sont pas couverts sans un job supplémentaire sur `macos-13`.
- **Xcode 27 pour l'iPhone, l'Apple TV et le Mac.** Les jobs iOS, tvOS et
  macOS tournent sur l'image `xcode-27` (ADR-0143) : AetherEngine ne compile
  plus sous Xcode 26.6, et App Store Connect refuse, à partir d'avril 2027,
  les builds faits avant le SDK 27. Une garde arrête le job si le SDK de
  l'image redescend sous 27.
- **IPA non signé.** Il ne s'installe pas tel quel : Sideloadly ou AltStore
  le resignent avec un identifiant Apple à l'installation. Sans compte
  développeur payant, l'app expire au bout de 7 jours. Un IPA signé (Ad Hoc,
  TestFlight) demanderait un compte Apple Developer, un certificat et un profil
  de provisionnement en secrets — voir `scripts/build-ios-ipa.sh --signed` pour
  le build local.
- **Minutes CI.** Le dépôt est privé : les minutes macOS comptent ×10 et les
  minutes Windows ×2. Un run complet consomme de l'ordre de 150–250 minutes du
  quota mensuel gratuit (2000).
