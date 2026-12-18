# ADR — Android : la reprise part de l'image clé, comme sous mpv

- **Statut :** accepté, gain non encore mesuré sur appareil
- **Date :** 2026-12-18
- **Portée :** `packages/onyx_player_android` : `KeyframeStart.kt` (nouveau), `PlayerHost.kt`,
  `test/.../KeyframeStartTest.kt`. Complète l'[ADR-0009](0009-lecteur-exoplayer-sur-android.md).

## Contexte

1. Ouvrir un média à un point de reprise, avec ExoPlayer, revient à lire depuis l'image clé qui
   précède, puis à décoder et jeter tout ce qui la sépare du point (media3 1.11.1,
   `ProgressiveMediaPeriod` : `getSeekPoints(…).first`, puis `SampleQueue.setStartTimeUs`).
2. Les `SeekParameters` n'y changent rien : `ExoPlayerImplInternal` ne les applique qu'à un saut
   sur une période déjà préparée. Le `exactSeek` du lecteur ne réglait donc pas le départ.
3. media3 sait sauter, avant le point, les images dont il ne dépend pas
   (`codecsToParseWithinGopSampleDependencies`, H.264 et H.265 par défaut), mais seulement dans le
   MP4. La bibliothèque est surtout en Matroska : tout le GOP est décodé.
4. Sur un HEVC 4K à GOP long, ce sont des secondes de décodage avant la première image, sur une
   puce de boîtier qui décode à peine plus vite que le temps réel. mpv avait le même coût, et le
   chemin Windows démarre sur l'image clé (`hr-seek=no` jusqu'à la première image).

## Décision

1. **Tant qu'aucune image de la séance n'a été montrée**, une ouverture à un point de reprise est
   suivie, une fois les pistes connues (la période est préparée), d'un saut au même point en
   `PREVIOUS_SYNC`. La lecture repart de l'image clé, affichée dès qu'elle est décodée. Les
   réglages de recherche reviennent aussitôt à ceux de l'appelant.
2. **Ensuite, la reprise est précise** : retour du transcodage, changement de qualité, sous-titre
   externe rechargé.
3. **L'appelant garde la main** : un saut demandé pendant le chargement, un arrêt ou une
   réouverture annulent le recalage. Un média sans index n'est pas touché : un `PREVIOUS_SYNC` y
   ramènerait la lecture à 0.

## Conséquences

- Une reprise sur Android tombe quelques secondes avant le point (au plus un GOP), comme sous
  Windows. Le contrôleur Dart s'y attend déjà : `AnnouncedPosition.landing` (10 s) tient le point
  annoncé jusqu'à l'atterrissage, et `resumeNeedsLateCorrection` ignore un départ en arrière.
- La règle vit dans `KeyframeStart`, sans Android, épinglée par `KeyframeStartTest`.
- Une montée de media3 doit revérifier les deux constats du contexte (initialisation de la
  période, portée des `SeekParameters`).
