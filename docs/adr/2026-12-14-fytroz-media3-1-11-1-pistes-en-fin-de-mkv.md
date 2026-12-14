# media3 1.11.1 : un MKV dont les pistes sont à la fin se reprend et se parcourt

- **Statut :** accepté
- **Date :** 2026-12-14
- **Portée :** `packages/onyx_player_android` : `build.gradle.kts`, `MatroskaResync.kt`, `test/.../ResyncingExtractorsFactoryTest.kt`.

## Contexte

1. Sur une TV TCL (Google TV), *Harry Potter à l'école des sorciers* en Direct Play repartait de 0 au lieu de 1375 s. Chaque avance ramenait au début. Passer en transcodage rendait la recherche.
2. Le fichier est écrit par HandBrake 1.11.2. Ses pistes (`Tracks`) sont à la fin du fichier, après l'image et l'index (`Cues`). C'est valide : l'en-tête (`SeekHead`) donne leur place.
3. L'extracteur de media3 1.11.0 va chercher l'index avant d'avoir lu les pistes. Il ne sait pas encore quelle piste sert à la recherche, et déclare le fichier non navigable. ExoPlayer ramène alors toute position demandée à 0, sans erreur. Les journaux du serveur le montrent : une requête depuis l'octet 0 à chaque avance.
4. media3 1.11.1 corrige ce cas (androidx/media, issue 3377) : les pistes d'abord, l'index ensuite.

## Décision

1. **media3 passe de 1.11.0 à 1.11.1, NextLib de 0.15.0 à 0.16.0**, la première version publiée pour elle. Pas de 1.12.0 : une montée mineure pour un seul défaut ne se justifie pas.
2. **`ResyncingExtractorsFactory` relaie `setParseHagcMetadata`**, la méthode `default` ajoutée par la 1.11.1. Un test vérifie que l'enveloppe relaie toutes les méthodes `default` de l'interface.
3. Pas de contournement côté Dart ni de recalcul de l'index dans l'enveloppe : le défaut est dans la bibliothèque, son correctif aussi.

## Conséquences

- L'en-tête et l'index du film, rejoués dans `MatroskaResyncExtractor` hors Android, donnent `isSeekable = false` en 1.11.0 et `true` en 1.11.1.
- `MatroskaExtractor.seek()` n'a pas changé entre les deux versions : le recalage de l'ADR `2026-11-27-tsuky-matroska-abime-sur-android` tient toujours.
- Un MKV sans aucun index reste non navigable en Direct Play sur Android.
- Seule une nouvelle version de l'app Android apporte le correctif. D'ici là, choisir une qualité transcodée contourne le défaut.
