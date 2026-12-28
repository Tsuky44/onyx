# AetherEngine monte de 7.42.0 à 7.83.0

> La version épinglée est depuis la 7.87.0 :
> [2026-12-28](2026-12-28-tsuky-aetherengine-7-87.md). Le reste tient.

- **Statut :** accepté, **non compilé** (écrit sous Windows). Le premier build Apple de la CI
  tranche ; la validation sur appareils reste à faire.
- **Date :** 2026-12-15
- **Portée :** `packages/onyx_player_apple` (iPhone, iPad, Mac, Apple TV) et les cinq
  `Package.resolved` des projets Xcode. Android, Windows, web et serveur ne changent pas.
- **Complète** l'[ADR-0038](0038-aetherengine-sur-les-appareils-apple.md) (version épinglée,
  blocage Xcode 26.6 levé) et remplace `docs/plan-montee-aetherengine-7.78.md`.

## Contexte

Le plugin était bloqué sur la 7.42 depuis que la 7.43 ne compilait plus sous Xcode 26.6
(`codecpar`, ADR-0038). La 7.49.0 a corrigé ce point, et le moteur a depuis une CI « Xcode 26
compatibility » hebdomadaire : verte le 2026-12-15 sur le commit qui prépare la 7.83.1, douze
commits de correctifs après la 7.83.0. Les notes de la 7.83.0 disent ne pas avoir pu lancer ce
build le jour de la sortie.

## Ce que l'analyse a trouvé

Comparaison des sources des tags `7.42.0` et `7.83.0`, limitée à ce que le plugin appelle.

| Point | Résultat |
|---|---|
| Méthodes, propriétés et `@Published` appelés | Tous présents, mêmes types et mêmes signatures. S'ajoutent `seek(to:exact:)` et `stop(reason:)` |
| `PlaybackPhase`, `VideoFormat`, `VideoRoute`, `AudioDelivery`, `SubtitleCue.Body` | Aucun cas ajouté ni retiré : les `switch` restent complets |
| `PlaybackErrorKind` | Cinq constantes ajoutées : `sourceFabricatesRanges`, `hlsFormatUnsupported`, `hlsIngestFailed`, `encryptedWithoutKey`, `decryptionFailed` |
| `LoadOptions` | Aucune option retirée ; `progressiveSegmentDelivery` vaut `true` par défaut, le plugin la règle lui-même |
| Composants optionnels (traits) | Tous désactivés par défaut, comme en 7.42 : rien ne change à l'édition des liens |
| Planchers | iOS 17.4, tvOS 17.4, macOS 14.4 (plus bas qu'avant). Le plugin garde iOS 18 / tvOS 18 / macOS 15 |
| Dépendances | FFmpegBuild 3.7.1 → 4.1.3 (FFmpeg 9.1), LibDovi 2.1.0 → 2.2.0, SMBClient 0.3.1 inchangé |

## Décision

**Épingler `.upToNextMinor(from: "7.83.0")`** dans les deux `Package.swift`, et poser les
révisions exactes dans les cinq `Package.resolved` (celles du `Package.resolved` du moteur au tag).

Le plugin s'adapte sur trois points :

- **Image dans l'image, chemin logiciel :** le contrôleur vient de
  `softwarePiPSource.makePictureInPictureController()` (moteur, depuis la 7.56). Son transport
  répond hors du thread principal, alors que notre délégué supposait le thread principal
  (`MainActor.assumeIsolated`) dans des rappels sans contrat de thread. Il rafraîchit aussi l'état
  lecture/pause de la fenêtre et borne les sauts à la durée. Le pont garde le contrôleur et ses
  rappels de cycle de vie (`pictureInPictureActive`, fermeture contre restauration, ADR-0103).
- **Fichier brut :** `vodStartsPromptly` lève l'attente d'AVPlayer après un **saut** (1,5 s en
  réserve, remplie à 1,5 fois la lecture). `FastStart` reste armé au démarrage avec ses seuils
  mesurés ; le premier des deux qui juge la réserve suffisante lance la lecture.
  `sourceTailPrefetchBytes` passe à 512 Ko, pour lire l'index d'un MKV long avec la tête du
  fichier au lieu d'un aller-retour de plus.
- **`sourceFabricatesRanges` → `unsupported`** : un intermédiaire qui renvoie d'autres octets que
  la plage demandée rend le fichier brut illisible, mais le HLS du serveur ne demande aucune
  plage. Le repli s'en sort. Les quatre autres nouvelles erreurs restent `unknown`.

## Conséquences

- **Son en arrière-plan sur iPhone et iPad.** Depuis la 7.69.1, une vidéo sur la route native
  continue son son écran verrouillé ou app quittée, tant que `backgroundPlaybackEnabled` vaut
  `true` (le défaut). La 7.42 gardait déjà la session vivante pendant la lecture ; c'était la
  politique d'arrière-plan d'AVPlayer qui coupait la route native. Le plugin garde le défaut : le passer à
  `false` couperait aussi l'image dans l'image. C'est ce qu'annonçait l'ADR-0103 (« lecture écran
  verrouillé »). La carte « À l'écoute » qui permet de le piloter écran éteint fait l'objet de
  [son propre ADR](2026-12-15-tsuky-carte-a-l-ecoute-sur-iphone.md).
- **Format vidéo sur Apple TV.** `videoFormat` lit `.sdr` tant que la télévision n'a pas
  confirmé le HDR (7.80.0, `dynamicRangeState`). Seule la ligne « Format vidéo » des statistiques
  le montre.
- **Non utilisé pour l'instant :** l'agrandissement (`upscalesLowResolutionVideo`,
  `upscalesFullHDVideo`), le cadrage qui suit les bandes noires (`setFillPictureArea`),
  `declaredPictureArea`, l'AirPlay du moteur (la diffusion garde son propre AVPlayer, ADR
  2026-12-08), le désentrelacement `deinterlaceDecomb`. Chacun est un chantier à part.
- Les ADR 0093, 0107 et 0119 raisonnent sur la 7.42. Le changement d'audio reconstruit toujours la
  session (0093 reste vrai). À relire si un cas correspondant échoue.

## À valider

1. **Build** : `flutter build ios --release --no-codesign`, `flutter build macos --release`,
   `flutter-tvos build tvos --release`, sous Xcode 27 : Xcode 26.6 refuse la 7.83.0
   (`keyFramePacket`, ADR-0143, reprise du 2026-12-16). Un build peut réécrire les
   `Package.resolved` : committer ce qu'il écrit.
2. **Appareils**, en plus de `docs/validation-lecture.md` :

| Cas | iPhone | Mac | Apple TV |
|---|---|---|---|
| Remux 4K : démarrage, puis saut loin : la lecture repart sans attente | × | × | × |
| Le MKV qui donnait « Source segment could not be produced » | | | × |
| Rafale de sauts, sous-titres PGS en arrière et en avant | × | × | × |
| Changement de piste audio, pendant l'ouverture aussi (ADR-0093) | × | × | × |
| HDR10, Dolby Vision, bascule de mode de l'écran, `FastStart` | × | | × |
| Atmos, puis un titre 5.1 juste après | | | × |
| Changement de qualité (HLS du serveur) et sous-titre externe | × | × | × |
| AV1, VP9 (chemin logiciel) | × | | × |
| Image dans l'image en VP9 : lecture/pause et sauts depuis la fenêtre | × | | |
| Écran verrouillé et app quittée sans la fenêtre : le son continue | × | | |
| Retour de l'économiseur d'écran sur une pause | | | × |

## Retour arrière

Remettre `7.42.0` dans les deux `Package.swift`, les cinq `Package.resolved` et les trois
fichiers Swift (`git revert` du commit), puis `dart run tool/sync_tvos.dart`.
