# ADR — Téléviseurs Samsung (Tizen) : paquet `.wgt` autonome pour le Samsung TV Store et Direct Play par AVPlay

- **Statut :** accepté, non encore essayé sur un téléviseur Samsung réel
- **Date :** 2026-12-09
- **Portée :** `app/tizen/` (`config.xml`, `icon.png`), `scripts/build-tizen.*`,
  `app/web/tizen_remote.js`, `app/web/index.html`,
  `app/lib/utils/tizen_user_agent.dart`, `AppPlatform.isTizen` / `AppPlatform.isWebTv`,
  `app/lib/services/tizen_host*.dart`,
  `app/lib/screens/player/playback/tizen_playback_session*.dart`,
  `app/lib/screens/player/playback/tizen_avplay_parser.dart`,
  `PlaybackCapabilities.tizen` (`app/lib/services/playback_capabilities.dart`),
  `app/lib/tv/tizen_exit_dialog.dart`, `app/lib/tv/nav/tv_back.dart`,
  `app/lib/screens/shell/shell_tv_back.dart`, `.github/workflows/release.yml`,
  `docs/tizen.md`.
- **Complète** l'ADR-0046 (build store), l'ADR-0076 (téléviseurs LG webOS) et l'ADR-0110 (navigation D-Pad).

## Contexte

Les téléviseurs Samsung tournent sous Tizen. Deux contraintes empêchent de reprendre tel quel le lanceur léger conçu pour LG webOS (ADR-0076) lorsque l'objectif est le **Samsung Apps TV Seller Office** :

1. **Refus des *Hosted Web Apps* sur le Store public** : pour un compte développeur standard, Samsung refuse les lanceurs qui redirigent vers une URL distante. L'application doit être empaquetée localement dans un `.wgt` autonome, sans dépendance CDN externe.
2. **Limites de `<video>` sur Tizen** : sur le moteur web de Tizen, un élément HTML5 `<video src="...">` gère mal les conteneurs Matroska / HEVC et échoue fréquemment lors du changement de piste audio (`audioTracks`). L'API native **`webapis.avplay`** est la voie officielle de Samsung pour le Direct Play matériel (MKV, HEVC 10 bits, HDR10/HDR10+, AC-3/E-AC-3, pistes audio multiples).
3. **Exigences QA du Samsung TV Store** :
   - enregistrement explicite des touches multimédias via `tizen.tvinputdevice.registerKey(...)` et gestion de la touche Retour (`keyCode` `10009`), sans intercepter l'appui long réservé au système ;
   - affichage obligatoire d'une boîte de dialogue de confirmation de sortie lorsque `Retour` est pressé à la racine, suivi de `tizen.application.getCurrentApplication().exit()` ;
   - cycle de vie strict d'AVPlay (`suspend()` / `restore()` sur `visibilitychange`, et `stop()` + `close()` à la fermeture du lecteur).

## Décision

### 1. Paquet `.wgt` autonome (`STORE_BUILD=true`, zéro CDN)

`scripts/build-tizen.sh` et `scripts/build-tizen.ps1` compilent Flutter Web en mode autonome :

```
flutter build web --release --no-web-resources-cdn --pwa-strategy=none --dart-define=STORE_BUILD=true
```

- `<base href="/">` est réécrit en `<base href="./">` dans le `index.html` packagé pour permettre le chargement depuis l'origine locale (`file://`) du `.wgt` (Flutter refusant `--base-href ./` en CLI).
- `$WEBAPIS/webapis/webapis.js` est injecté uniquement dans le `index.html` packagé du `.wgt` (aucun 404 dans `server/webui`).
- `hls.min.js` est embarqué localement dans le `.wgt` et chargé en priorité avant tout repli CDN (`_HlsScript`).
- `webDefaultBaseUrl(Uri.base)` renvoie `''` sur une origine `file://` ou `widget://` (évitant la `StateError` de `Uri.base.origin`), afin que l'écran de connexion demande l'adresse du serveur Onyx privé.

*Alternative écartée :* `flutter-tizen` (`.tpk` natif). Onyx est sur Flutter `>=3.50.1` avec plusieurs plugins sans portage Tizen et un lecteur dédié à écrire en C++/Tizen ; le `.wgt` autonome réutilise immédiatement l'ensemble de l'UI TV, du D-Pad et de l'appairage QR existants.

### 2. Détection plateforme et télécommande Samsung

- `AppPlatform.isTizen` détecte `\btizen\b` dans l'agent utilisateur ; `AppPlatform.isWebTv` mutualise `isWebOS || isTizen` pour `TvMode`, `LiteMode`, `isTouchBrowser`, les sous-titres `liveSubtitles` et les prédicats du lecteur.
- `app/web/tizen_remote.js` est chargé synchroniquement avant `flutter_bootstrap.js` : il enregistre les touches multimédias auprès de `tizen.tvinputdevice` et réécrit `10009` → `Escape` (en ignorant `event.repeat` pour préserver la fermeture forcée sur appui long) ainsi que `10252` (`MediaPlayPause`) et les touches de transport.

### 3. Direct Play par `webapis.avplay` et repli HLS par `<video>` + `hls.js`

- `TizenPlaybackSession` confie les fichiers bruts (Direct Play) à `webapis.avplay` via `<object type="application/avplayer">`. Pendant la lecture, le fond du lecteur et du document devient transparent afin que le plan vidéo matériel apparaisse sous l'interface Flutter (`LiveSubtitleLayer` dessine les sous-titres WebVTT par-dessus, comme sur webOS).
- Le repli HLS (`.m3u8` transcodé JIT par le serveur, ou navigateur sans `$WEBAPIS`) est délégué à `WebOSPlaybackSession` (`<video>` + `hls.js` local + passerelle `WebPlayback`), qui gère déjà les playlists EVENT JIT d'Onyx.
- `TizenPlaybackSession` libère systématiquement le décodeur matériel (`stop()` + `close()`) à l'arrêt et suspend/restaure la session sur `visibilitychange`.
- `PlaybackCapabilities.tizen()` déclare H.264, HEVC 10 bits HDR10, AAC, AC-3, E-AC-3 en 5.1, et **exclut toujours** Dolby Vision (`dolbyVision: false`, `dolbyVisionInDirectPlay: false`), DTS et TrueHD (absents des téléviseurs Samsung depuis 2018) afin que le serveur bascule proprement en HLS plutôt que de lire sans son ou avec de fausses couleurs.

### 4. Confirmation de sortie sur `Retour` racine

- `TizenExitDialog.show` affiche un dialogue `AlertDialog` traduit (FR/EN) branché en règle 4 de `TvBack` (mode `dpad`) et dans `ShellTvBack` (mode `legacy`) uniquement sur `AppPlatform.isTizen`. Confirmer appelle `TizenHost.exitApp()` (`tizen.application.getCurrentApplication().exit()`).
- Les autres plateformes (Apple TV, Android TV, LG webOS) conservent exactement leur comportement existant.

### 5. Signature en CI et essai sans publication (ajout du 2026-12-17)

- `scripts/ci/sign-tizen.sh` signe le `.wgt` dans le job `build-tizen`, avec le certificat Samsung des secrets `TIZEN_*`. Le CLI de Tizen Studio range les mots de passe dans le trousseau du bureau, absent d'un runner : le script les écrit dans `profiles.xml` et efface ce fichier en sortie.
- Dans une publication normale, une signature ratée laisse le `.wgt` non signé et ne bloque pas les autres plateformes.
- L'entrée `tizen_test` de `release.yml` ne construit que le `.wgt` et saute `test` et `publish`. Elle vit dans ce workflow parce qu'un `workflow_dispatch` doit exister sur `master` pour être lançable : un workflow séparé ne serait pas utilisable depuis `tsuky` avant une mise en production.

## Conséquences

- Le paquet `.wgt` est autonome et prêt à être signé via Tizen Studio (`tizen package -t wgt -s <profil>`) pour installation `sdb` ou soumission sur le Samsung Apps TV Seller Office (`docs/tizen.md`).
- Comme le `.wgt` embarque le client Flutter Web, une mise à jour de l'interface client nécessite une nouvelle soumission sur le Samsung Store (contrairement au lanceur dev-mode de LG).
- Cible : Tizen 5.5 / 6.0+ (modèles 2020–2021 et plus récents). Le comportement réel d'`AVPlay` (transparence du canvas CanvasKit, pistes audio MKV, `suspend`/`restore`) reste à vérifier dans l'émulateur Tizen Studio puis sur un téléviseur Samsung physique.
