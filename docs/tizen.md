# Construire, tester et soumettre Onyx sur Samsung TV (Tizen)

L'application Samsung TV est un paquet `.wgt` **autonome** destiné au
**Samsung Apps TV Seller Office** :

- le bundle Flutter Web est embarqué directement dans le `.wgt` (`STORE_BUILD=true`,
  CanvasKit et `hls.min.js` en local, sans CDN externe) ;
- la lecture **Direct Play** passe par le lecteur matériel natif Samsung
  **`webapis.avplay`** (MKV, HEVC 10 bits, HDR10/HDR10+, AC-3 / E-AC-3, pistes
  audio multiples), avec repli automatique en HLS (`<video>` + `hls.min.js`)
  pour les formats absents de Samsung (DTS, TrueHD, Dolby Vision profil 5) ;
- la télécommande Samsung est traduite avant Flutter par `app/web/tizen_remote.js`
  (déclaration `tizen.tvinputdevice.registerKey`, Retour `10009`), avec boîte de
  confirmation de sortie à la racine (`tizen.application.getCurrentApplication().exit()`).
- sur un champ de texte, OK ouvre un champ HTML de la page
  (`app/web/tizen_keyboard.js`), sur lequel le clavier Samsung s'affiche ;
  « Terminé » valide, « Annuler » et Retour referment sans valider.

**Cible :** téléviseurs Samsung sous **Tizen 5.5 / 6.0+** (modèles 2020–2021 et
plus récents).

## 1. Construire le paquet `.wgt`

Sous Windows :

```powershell
.\scripts\build-tizen.ps1
```

Sous macOS / Linux :

```bash
bash scripts/build-tizen.sh
```

Le script assemble le dossier `app/build/tizen/stage/` et génère
`app/build/tizen/Onyx-<version>-tizen.wgt`.

Si **Tizen Studio CLI** (`tizen`) est dans le `PATH` et que la variable
`TIZEN_SECURITY_PROFILE` est renseignée, le paquet est signé automatiquement.
Sinon, un `.wgt` non signé est produit pour inspection, et vous pouvez le signer
ensuite avec votre profil Samsung :

```bash
tizen package -t wgt -s <votre-profil-samsung> -o app/build/tizen -- app/build/tizen/stage
```

## 2. Configurer le certificat Samsung (Tizen Studio)

1. Installer **Tizen Studio** (avec l'extension **TV Extensions** et **Samsung
   Certificate Extension** dans le Package Manager).
2. Ouvrir le **Certificate Manager** et créer un profil **Samsung** (Author +
   Distributor) connecté à votre compte Samsung.
   - Pour installer sur votre propre TV en mode développeur : ajouter le **DUID**
     de la TV dans le certificat Distributor.
   - Pour soumettre sur le **Samsung Apps TV Seller Office** : utiliser un
     certificat Distributor de type **Public / Store** (sans DUID).
3. Vérifier le nom du profil avec `tizen security-profiles list`, puis le passer
   dans `TIZEN_SECURITY_PROFILE`.

### Faire signer le `.wgt` par GitHub Actions

Le job `build-tizen` de `release.yml` signe le paquet avec
`scripts/ci/sign-tizen.sh` dès que ces quatre secrets du dépôt existent :

| Secret | Contenu |
|---|---|
| `TIZEN_AUTHOR_P12` | `author.p12` en base64 |
| `TIZEN_AUTHOR_PASSWORD` | son mot de passe |
| `TIZEN_DISTRIBUTOR_P12` | `distributor.p12` en base64 |
| `TIZEN_DISTRIBUTOR_PASSWORD` | son mot de passe |

Pour obtenir un `.wgt` **sans rien publier**, lancer *Actions → Release → Run
workflow* sur une branche personnelle en cochant **Essai Samsung**, ou :

```bash
gh workflow run release.yml --ref <branche> -f tizen_test=true
```

Le paquet est l'artefact `store-tizen` du run (gardé 7 jours). Sans les secrets,
un essai signe avec un certificat jetable : cela valide la chaîne, mais une TV
refuse ce paquet.

Un certificat de développement ne vaut que pour les TV dont le DUID figure dans
le certificat Distributor : ajouter une TV demande de refaire ce certificat et de
remplacer `TIZEN_DISTRIBUTOR_P12`. Le dépôt étant public, l'artefact l'est aussi,
avec ce que le certificat contient (nom de l'auteur, DUID).

## 3. Tester sur l'émulateur Tizen ou sur une vraie TV

### Passer la TV en mode développeur
1. Ouvrir l'app **Apps** sur la TV Samsung, taper **`12345`** à la télécommande.
2. Activer **Developer mode**, saisir l'adresse IP de votre PC, puis redémarrer
   la TV.

### Installer et lancer avec `sdb` / `tizen`
```bash
sdb connect <IP_DE_LA_TV>
tizen install -n Onyx-<version>-tizen.wgt -t <ID_DE_LA_TV>
```

Au premier lancement :
1. Saisir l'adresse du serveur Onyx (ex. `http://192.168.1.20:8080` ou votre URL
   HTTPS).
2. Se connecter avec identifiant / mot de passe ou en scannant le QR code depuis
   un téléphone déjà connecté à Onyx.

### Lire la console

Elle est muette sur Tizen (`app/web/tizen_console.js`), pour qu'aucun texte
technique ne s'affiche par-dessus l'app. Le journal reste dans **Paramètres →
Journal**. Pour la rétablir, dans l'inspecteur web, puis relancer l'app :

```js
localStorage.setItem('onyx_console', '1')
```

## 4. Soumettre sur le Samsung Apps TV Seller Office

1. **Compte & Partner Group** : créer un compte sur
   `seller.samsungapps.com/tv`. Pour publier hors des États-Unis (ex. France /
   Europe), demander l'adhésion au **Partner Group** (*Membership → Group
   Information → Request Partnership*).
2. **Identifiant d'application** : si Samsung ou Tizen Studio vous attribue un
   Package ID différent de `comtsukyon`, passer `TIZEN_PACKAGE_ID=<id10chars>`
   et `TIZEN_APP_ID=<id10chars>.Onyx` au script de build.
3. **Environnement de test QA** : fournir dans le dossier de soumission :
   - l'URL d'un serveur Onyx de démonstration accessible publiquement (avec des
     médias libres de droits) ;
   - un compte de test (identifiant + mot de passe) ;
   - une note précisant qu'Onyx est un lecteur pour serveur média personnel ne
     fournissant aucun contenu intégré.
4. **Assets graphiques exacts** :
   - Icône moderne : Foreground `1920×1080` PNG (< 300 ko) + Background
     `1920×1080` JPG (ne pas écrire « Onyx » dans la tuile promotionnelle) ;
   - 4 captures d'écran `1920×1080` JPEG (< 500 ko) prises sur émulateur ou TV ;
   - Document *UI Description* (parcours télécommande) et URL publique de
     politique de confidentialité (`privacy.html`).
5. **Matrice de modèles** : sélectionner les groupes de modèles **2020 / 2021 et
   plus récents** (Tizen 5.5+).
6. **Points vérifiés en QA** :
   - Touche Retour (`10009`) : remonte d'un niveau dans les sous-écrans, ouvre
     la confirmation « Quitter Onyx ? » à la racine, ne bloque jamais l'appui
     long ;
   - Coupure réseau en lecture : affiche un écran d'erreur récupérable sans
     fermer l'app ;
   - Mise en veille / bascule d'app : `AVPlay` suspend puis restaure proprement
     la session, et appelle `stop()` + `close()` à la sortie du lecteur.
