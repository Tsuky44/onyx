# Plan — monter AetherEngine de 7.42.0 à 7.78.0

- **Date :** 2026-12-03
- **Statut :** remplacé le 2026-12-15 par la montée directe à la 7.83.0
  ([ADR](adr/2026-12-15-tsuky-aetherengine-7-83.md)). Gardé pour son analyse.
- **Portée :** `packages/onyx_player_apple` (iPhone, iPad, Mac, Apple TV). Android, Windows, web
  et serveur ne changent pas.
- **Hors portée :** l'upscaling. C'est un second chantier (voir à la fin).

## Ce que l'analyse a trouvé

Comparaison **statique** de l'API publique entre les deux tags, limitée à ce que le plugin appelle.
Elle ne remplace pas une compilation.

| Point | Résultat |
|---|---|
| Méthodes et propriétés appelées | Toutes présentes. `seek(to:)` reste ; `seek(to:exact:)` s'ajoute |
| `PlaybackPhase`, `VideoFormat`, `VideoRoute`, `AudioDelivery`, corps des sous-titres | Aucun cas ajouté ni retiré : les `switch` restent complets |
| `PlaybackErrorKind` | 3 cas ajoutés : `sourceFabricatesRanges`, `hlsFormatUnsupported`, `hlsIngestFailed` |
| `TrackInfo` | `profile` retiré (non utilisé), `isVisualImpaired` ajouté |
| `LoadOptions` | Aucune option retirée, 30 ajoutées |
| `progressiveSegmentDelivery` | Passe à `true` par défaut ; le plugin la règle déjà lui-même |
| Écran verrouillé, télécommande système | Le moteur ne les prend pas par défaut (`ownsAudioNowPlaying` et les deux options vidéo à `false`) |
| Planchers | Inchangés : iOS 18, tvOS 18, macOS 15, `swift-tools-version` 6.1 |
| Dépendances transitives | FFmpegBuild 3.7.1 → 3.19.3, LibDovi 2.1.0 → 2.2.0, SMBClient inchangé |

### Le blocage de l'ADR-0038

L'ADR interdit de dépasser la 7.42 : Xcode 26.6 refusait de compiler la 7.43 (`codecpar`). La note
de la 7.49.0 dit avoir corrigé ce point, vérifié par l'auteur avec Xcode 26.3. La version que
l'auteur teste officiellement reste Xcode 27. **Seul un build sous 26.6 tranchera.**

### Le changement de comportement à décider

Depuis la 7.69.1, une vidéo native sur **iPhone et iPad** peut **continuer le son en arrière-plan**
tant que `backgroundPlaybackEnabled` vaut `true`, sa valeur par défaut. Le plugin ne la règle pas
et `Info.plist` déclare le mode `audio`. À vérifier : quitter l'app sans image dans l'image, et
verrouiller l'écran. Si le son ne doit pas continuer, poser `engine.backgroundPlaybackEnabled`
à `false` ; il faudra alors revérifier l'image dans l'image et l'écran verrouillé (ADR-0103).

## Les étapes

### 0. Partir propre

La branche `tsuky` a des modifications en cours (mise à jour depuis GitHub). Les committer
d'abord, pour que la montée tienne dans ses propres commits et se retire d'un seul `revert`.

### 1. Obtenir un moyen de compiler sans publier

`ci.yml` ne tourne que sous Ubuntu. Les seuls builds Apple sont dans `release.yml` et `tvos.yml`,
qui **envoient sur TestFlight** : ne pas les utiliser pour cet essai. Deux voies :

- **A. Fytroz compile sur son Mac** : `flutter build ios --release --no-codesign`,
  `flutter build macos --release`, `flutter-tvos build tvos --release`.
- **B. Un workflow de compilation seule** (`apple-compile.yml`) : déclenché par un push sur
  `apple-compile/**` (un `workflow_dispatch` exigerait que le fichier soit déjà sur `master`),
  trois builds non signés, aucun secret, aucun envoi. Il rend les `Package.resolved` régénérés en
  artefact, pour les committer depuis Windows.

### 2. Changer la version

- `packages/onyx_player_apple/darwin/onyx_player_apple/Package.swift` :
  `.upToNextMinor(from: "7.78.0")`
- `packages/onyx_player_apple/tvos/Package.swift` : la même ligne
  (`onyx_player_apple_sources_test.dart` exige qu'elles soient identiques).

### 3. Adapter le code

`StatusMapping.swift`, dans `errorKind` : ranger `.sourceFabricatesRanges` avec les erreurs
`.source`. Les deux autres cas concernent l'ingestion HLS par le moteur ; le `default` les
couvre. Puis recopier vers tvOS :

```bash
cd packages/onyx_player_apple && dart run tool/sync_tvos.dart
```

Le contrat Pigeon ne change pas.

### 4. Régénérer les verrous

Cinq `Package.resolved`, par un build sur Mac ou par le workflow de l'étape 1, pas à la main :

- `app/ios/Runner.xcworkspace/…` et `app/ios/Runner.xcodeproj/project.xcworkspace/…`
- `app/macos/Runner.xcworkspace/…` et `app/macos/Runner.xcodeproj/project.xcworkspace/…`
- `app/tvos/Runner.xcworkspace/…`

### 5. Vérifier sous Windows

```bash
cd app && flutter test test/onyx_player_apple_sources_test.dart test/aether_failure_test.dart test/aether_tracks_test.dart test/aether_video_fit_test.dart test/tvos_plugins_linkable_test.dart
```

puis `graphify update .`.

### 6. Valider sur appareils (avec Fytroz)

En plus de `docs/validation-lecture.md` :

| Cas | iPhone | Mac | Apple TV |
|---|---|---|---|
| Remux 4K : temps de démarrage, pas de mise en tampon répétée | × | × | × |
| Le MKV qui donnait « Source segment could not be produced » | | | × |
| Rafale de seeks, puis sous-titres PGS en arrière et en avant | × | × | × |
| Changement de piste audio, pendant l'ouverture aussi (ADR-0093) | × | × | × |
| HDR10, Dolby Vision, bascule de mode de l'écran, `FastStart` | × | | × |
| Atmos, puis un titre 5.1 juste après | | | × |
| Changement de qualité (HLS du serveur) et sous-titre externe | × | × | × |
| AV1 | × | | × |
| Fichier téléchargé, hors ligne | × | | |
| Image dans l'image : ouvrir, fermer, restaurer | × | | |
| Arrière-plan et écran verrouillé (voir plus haut) | × | | |
| Retour de l'économiseur d'écran sur une pause | | | × |

### 7. Écrire la décision

- Mettre à jour l'ADR-0038 : nouvelle version épinglée, levée du blocage, résultat Xcode 26.6.
- Si le choix sur l'arrière-plan change, le noter dans l'ADR-0103.
- Les ADR 0093, 0107 et 0119 raisonnent sur la 7.42 : à relire si un cas correspondant échoue.
- `app/assets/legal/third_party.txt` et `.en.txt` citent AetherEngine sans version : rien
  d'obligé pour la montée.

### 8. Fusionner

`tsuky` → `beta` selon le workflow habituel, après l'étape 6. **Aucune release Apple depuis
`tsuky`** : c'est le périmètre de Fytroz.

## Si ça ne compile pas

Garder la 7.42 et noter l'erreur dans l'ADR-0038. L'autre issue est le passage à Xcode 27
(ADR-0143, suspendu pour une raison sans rapport : un Pod au plancher iOS 13), à faire de toute
façon avant avril 2027.

## Retour arrière

Remettre les deux lignes `Package.swift`, les cinq `Package.resolved` et le cas ajouté dans
`StatusMapping.swift`.

## Chantier suivant : l'upscaling

Seulement après validation de la montée.

- Apple TV d'abord, réglage désactivé par défaut, textes FR et EN.
- Options `upscalesFullHDVideo` et `upscalesLowResolutionVideo`, passées par le contrat Pigeon.
- Remonter `activeUpscale` dans les statistiques de lecture, pour savoir s'il tourne vraiment.
- Il fait quitter AVPlayer : revalider Atmos, image HDR non touchée, chauffe.
- Il demande tvOS 26 au minimum. Un ADR à écrire.
