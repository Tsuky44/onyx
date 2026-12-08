# Diffuser sur un téléviseur sans Onyx : Chromecast et AirPlay

- **Statut :** accepté. Le serveur est couvert par ses tests, l'app par des tests écrits mais
  **jamais lancés sur le poste de développement** (ni Flutter ni Xcode sous Windows : la CI
  tranche). **Rien n'a été regardé tourner sur un Chromecast ni sur une Apple TV** : la liste de
  ce qui reste à essayer est en bas.
- **Date :** 2026-12-08
- **Portée :** côté serveur, `server/playbackauth/cast.go` (nouveau), `store.go`,
  `server/handlers/playback_tickets.go`. Côté app, `app/lib/services/cast/` (nouveau),
  `widgets/global/cast_sheet.dart` et `cast_button.dart`, `screens/cast/cast_remote_screen.dart`,
  `screens/player/hooks/player_cast.dart`, `services/api/playback.dart`, le manifeste Android et
  l'`Info.plist` iOS. Côté paquet, `packages/onyx_player_apple` (`AirPlayCast.swift`,
  `lib/src/airplay.dart`).
  **Remplace l'ADR-0055.** Contredit, en le disant, une décision de
  `2026-12-03-tsuky-envoyer-sur-un-appareil.md` et s'écarte de
  `2026-12-04-tsuky-un-seul-selecteur-d-appareil.md` (voir « Écarts »).

## Contexte

Demande de l'utilisateur : diffuser depuis le téléphone (iPhone et Android) vers une télé qui n'a
pas l'app Onyx, par Chromecast et par AirPlay. « Envoyer sur un appareil » ne couvre que les
appareils où Onyx est installé.

L'ADR-0055 avait refusé les deux, faute d'appareil pour les essayer, et laissé quatre questions.
Ce que l'étude du code a montré depuis :

- **Le téléviseur peut déjà lire un flux du serveur.** L'URL d'une session HLS porte le ticket
  de lecture (`?ticket=`), `ProtectPlaylist` le propage aux segments, et le serveur répond en
  CORS ouvert. Le récepteur par défaut de Google lit le HLS : il n'y a donc **pas de récepteur à
  nous à héberger**, contrairement à ce que craignait l'ADR-0055 (elle pensait au MKV et à un
  ticket porté par un en-tête).
- **Le ticket ordinaire ne tient pas** : il vit 15 minutes et c'est l'app qui le renouvelle. Un
  téléphone posé sur le canapé s'endort, et `GuardWriter` coupe alors le flux du téléviseur.
- **AirPlay ne peut pas partir du lecteur de l'app** : AetherEngine sert à AVPlayer un flux local
  au téléphone (ADR-0038), que l'Apple TV ne joint pas.

## Décision

1. **Le téléviseur lit une session HLS du serveur, avec ses capacités à lui** (ADR-0014). Le
   téléphone la demande par `/start` en déclarant ce que décode le récepteur, pas ce qu'il décode
   lui-même (`CastProfile`) : MPEG-TS, H.264 8 bits, AAC stéréo, 1080p pour un Chromecast (ce que
   lisent tous les modèles ; rien ne dit au téléphone qu'il s'agit d'un modèle 4K) ; fMP4, HEVC
   10 bits, HDR, son multicanal et recopie de l'image (`remux=1`) pour une Apple TV. `purge` n'est
   pas envoyé : la session du téléviseur ne ferme pas celles des autres lecteurs du compte.
2. **Chromecast : le récepteur média par défaut de Google** (`CC1AD845`). Rien à héberger ni à
   enregistrer, donc rien qui dépende d'une adresse HTTPS publique.
3. **Un ticket de diffusion** (`purpose: "cast"`, `Store.IssueCast`). Son échéance glisse : chaque
   requête du téléviseur la repousse de 30 minutes (`CastIdle`), dans la limite de 8 heures
   (`CastLimit`). C'est donc **le téléviseur qui le garde en vie en lisant**, et il tombe seul une
   demi-heure après la dernière requête. `GuardWriter` revient au store chaque minute pour un tel
   ticket, afin qu'une longue réponse profite du glissement et qu'une révocation coupe vite.
   Il reste lié à un compte et à un média, se révoque à l'arrêt de la diffusion, et ne sort
   jamais de la mémoire du serveur.
4. **Le téléphone est la télécommande et rapporte la progression** (`CastPlayback`) : toutes les
   10 secondes, la position que donne le récepteur part à `/api/progress`, et la fin de lecture y
   part avec `is_finished`. Le serveur décide du « vu », comme pour le lecteur. Téléphone
   endormi, le film continue et la progression reprend à son réveil.
5. **Les sauts** : une session HLS grandit au fil du transcodage. Reculer jusqu'à son début ou
   avancer de moins de 30 secondes se fait dans la session ; au-delà, le téléphone ouvre une
   session neuve à l'endroit voulu et ferme l'ancienne (`CastSeekPlan`). Changer de piste audio,
   poser ou retirer un sous-titre image (incrusté par le serveur) ouvre aussi une session neuve.
   Les sous-titres texte vont au Chromecast en WebVTT, décalés sur le début de la session, et se
   changent sans recharger.
6. **Google Cast par `flutter_chrome_cast`, épinglé `>=1.5.0 <2.0.0`.** La 2.0.0 n'applique plus
   `kotlin-android`, que `android.builtInKotlin=false` rend obligatoire ici (le piège déjà
   rencontré avec mobile_scanner). Le paquet n'a de code natif que pour Android et iOS ; son Dart
   n'est importé que derrière un import conditionnel et un test de plateforme
   (`GoogleCastBackend`).
7. **AirPlay écrit par nous, dans `onyx_player_apple`**, iPhone et iPad seulement : un AVPlayer
   à part (`allowsExternalPlayback`), sans image sur le téléphone, qui lit la session du serveur.
   L'écran se choisit par le bouton AirPlay du système (`AVRoutePickerView`), le seul moyen
   qu'Apple donne ; une fois choisi, il apparaît comme une ligne de la feuille.
8. **Une interface, deux adaptateurs** : `CastReceiver` (charger, lecture, pause, saut, piste
   texte, arrêt, état). `CastPlayback` ne connaît qu'elle ; les tests en donnent une doublure.
9. **Dans l'app** : un bouton sur la fiche (film, série) et dans le lecteur, sur téléphone et
   tablette seulement ; une feuille « Diffuser sur… » ; un écran télécommande (lecture, pause,
   ±10 s, barre de temps, audio, sous-titres, arrêt). Depuis le lecteur, la diffusion reprend à
   la seconde, à la piste audio et au sous-titre en cours, puis le lecteur se ferme. Textes en
   français et en anglais.

### Réponses aux questions de l'ADR-0055

- *Qui lit ?* Une session HLS du serveur, aux capacités du récepteur (décision 1).
- *Qui a le droit de lire ?* Un ticket de diffusion que la lecture elle-même prolonge
  (décision 3).
- *Qui tient la progression ?* Le téléphone la rapporte (décision 4).
- *Où vit le récepteur Chromecast ?* Nulle part : celui de Google (décision 2).

### Écarts

- **Contredit `2026-12-03-tsuky-envoyer-sur-un-appareil.md`** (« Écarté : Google Cast,
  AirPlay », parce qu'ils changent ce qui lit et ne couvrent pas toutes les cibles). La raison
  reste vraie, mais la demande est précisément le téléviseur où Onyx ne s'installe pas. Les deux
  coexistent : « Envoyer sur un appareil » ouvre Onyx là où il existe, « Diffuser » sert le reste.
- **S'écarte de `2026-12-04-tsuky-un-seul-selecteur-d-appareil.md`** : « Diffuser sur… » est une
  feuille à part, pas une section de `DevicePicker`. Celui-ci relit la liste des appareils du
  compte auprès du serveur ; les téléviseurs d'ici se découvrent sur le réseau local, sans
  compte, et l'écran AirPlay ne se choisit que par un bouton du système. La feuille reprend les
  mêmes lignes (`DevicePickerRow`, `DevicePickerSection`) pour garder l'allure.
- **La découverte sur le réseau local**, écartée par la même ADR du 3 décembre, revient pour
  cette seule fonction : c'est le SDK de Google qui la porte, pas une pile à nous.

### Écarté

- **Un récepteur Chromecast à nous** : il lui faudrait une adresse HTTPS publique et un
  enregistrement auprès de Google, pour ne rien lire de plus que le récepteur par défaut.
- **Laisser le serveur déduire la progression de la session** : il ne sait pas ce que le
  téléviseur a réellement affiché (tampon, pause).
- **Renouveler le ticket depuis le téléphone seulement** : c'est la panne décrite en contexte.
- **`flutter_chrome_cast` 2.x**, pour la raison de la décision 6.
- **Des sous-titres texte en AirPlay** : la session HLS ne les publie pas d'une façon qu'une
  sortie AirPlay sache choisir, et le serveur n'incruste que les sous-titres image. À reprendre
  avec les pistes texte de la session (ADR-0031).

## Conséquences

- Le téléviseur doit joindre le serveur **à l'adresse que connaît le téléphone**. Un serveur
  atteint par un VPN propre au téléphone ne se diffuse pas ; l'écran télécommande le dit quand le
  récepteur échoue.
- Une diffusion est toujours un transcodage ou une recopie par le serveur (jamais le fichier tel
  quel), et un Chromecast reçoit au plus du 1080p SDR stéréo.
- La reprise de la télécommande après fermeture de l'app n'existe que sur Android
  (`CastResume`) : sur iPhone, ouvrir le contexte Cast déclenche la demande d'accès au réseau
  local, qui n'a pas sa place à l'ouverture d'une fiche ; et une lecture AirPlay s'arrête avec
  l'app.
- iOS demande l'accès au réseau local à la première ouverture de « Diffuser sur… »
  (`NSBonjourServices`, `NSLocalNetworkUsageDescription`).
- Nouvelles dépendances transitives : `get`, `marquee`, `permission_handler`, `rxdart`.
  `permission_handler` ajoute son code natif au client Windows et au web, où rien ne l'appelle.
  Le Dart du paquet Cast est compilé partout (ses widgets importent Material) sans être
  exécuté hors téléphone.
  `pubspec.lock` est à régénérer par un `flutter pub get` (pas de Flutter sur le poste où ceci a
  été écrit).
- Sur iOS, le SDK Google Cast (`SRGSSR/google-cast-sdk`) est épinglé en 4.8.4 dans les deux
  `Package.resolved` de `app/ios/`. `flutter_chrome_cast` 1.5.0 se déclare pour iOS 15 et demande
  le SDK « à partir de 4.8.4 » ; sans épingle, Xcode prend la 4.8.6, qui exige iOS 16, et refuse
  de compiler (« The package product 'GoogleCast' requires minimum platform version 16.0 […] but
  this target supports 15.0 », release du 2026-12-08). L'épingle saute le jour où le plugin se
  déclare pour iOS 16.
- Sur Android, l'app et ses modules compilent contre l'API 37 (`compileSdk = 37` dans
  `app/android/app/build.gradle.kts`, même valeur forcée dans `app/android/build.gradle.kts`), et
  non plus contre le 36 par défaut de Flutter 3.50 : `permission_handler_android` 14, tiré par le
  paquet Cast, lit des symboles de l'API 37 et ne compilait pas (release du 2026-12-08).
  `targetSdk` ne change pas.
- Épinglé par `server/playbackauth/cast_test.go`, `server/handlers/playback_tickets_test.go`,
  `app/test/cast_playback_test.dart`, `cast_seek_test.dart` et `cast_sheet_test.dart`.

## À essayer sur de vrais appareils

Rien de ce qui suit ne se vérifie par un test :

- la compilation Android du plugin Cast avec le Gradle et le Kotlin du projet, et celle du Swift
  d'`AirPlayCast` (iOS, et tvOS où il est compilé à vide) ;
- la découverte d'un Chromecast, et sur iPhone la demande d'accès au réseau local ;
- la lecture par un Chromecast d'un serveur en `http://` et d'un serveur en HTTPS ;
- la lecture, la pause, les sauts proches et lointains, le changement de piste audio et de
  sous-titres, sur Chromecast puis sur Apple TV ;
- AirPlay : le nom de l'écran lu avant toute lecture, le HDR et le son multicanal, la sortie
  rendue au téléphone depuis le Centre de contrôle ;
- une longue lecture téléphone verrouillé : le ticket tient, la progression reprend au réveil ;
- la reprise de la télécommande après fermeture de l'app (Android) ;
- la présence du plugin Cast dans l'APK installé sur une Android TV, où il ne doit rien faire.
