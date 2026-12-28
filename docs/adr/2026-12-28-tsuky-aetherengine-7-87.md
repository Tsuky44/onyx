# AetherEngine 7.87 : ouvrir plus vite et ne rien télécharger deux fois

- **Statut** : Accepté, **non compilé** (écrit sous Windows) et **non mesuré sur
  un appareil**. Le premier build Apple de la CI tranche.
- **Date** : 2026-12-28
- **Portée** : `packages/onyx_player_apple`, les cinq `Package.resolved`,
  `app/lib/screens/player/playback/aether_*.dart`, `subtitle_bitmap_overlay.dart`,
  `audio_track_pairing.dart`
- **Complète** l'ADR [2026-12-15, AetherEngine 7.83](2026-12-15-tsuky-aetherengine-7-83.md),
  dont la version épinglée est remplacée.
- **Contredit** l'ADR
  [de l'épisode suivant](2026-12-28-tsuky-l-episode-suivant-se-precharge-au-generique.md)
  sur un point : Apple avance maintenant des octets, parce que le moteur sait le
  faire sans second lecteur.

## Contexte

La 7.87.0 est la dernière version publiée (7.83.0 chez nous). De 7.83 à 7.87,
les types que le plugin lit n'ont que des ajouts. Elle apporte de quoi partager
les octets d'un fichier entre ses lecteurs. FFmpegBuild passe de 4.1.3 à 4.4.0,
LibDovi de 2.2.0 à 2.3.0.

## Décision

Épingler `.upToNextMinor(from: "7.87.0")`, et régler l'ouverture du fichier brut.
Une session HLS du serveur ne change pas.

| Réglage | Valeur | Pourquoi |
|---|---|---|
| `sharesSourceBytes` | oui | Le lecteur de sous-titres retéléchargeait le film à côté de la connexion tenue. Banc du moteur à 18 Mb/s : 290 → 210 Mo, remise en tampon 27 → 9 s |
| `vodSegmentDuration` | 2 s (4 avant) | Un départ et un saut attendent des segments entiers |
| `skipsContainerAttachments` | oui | Sur une connexion tenue, les polices jointes se lisent avant la première image ; l'app ne s'en sert pas |
| `generatesBackgroundScrubPreviews` | non | Les vignettes viennent du serveur |
| `audioSourceStreamIndex` | la piste choisie | La langue seule peut prendre l'autre piste française, et la corriger reconstruit la session (ADR-0093) |

- **Épisode suivant** : `AetherEngine.prewarm` garde le début et l'index pendant
  le générique. Le moteur ne sait rendre que tout ce qu'il garde, donc
  `SourcePreload` retient quelle URL est en cours.
- **Débit reçu** : `receivingBps()` répond en lecture directe, d'après
  `demuxerBytesFetched`. `networkThroughputMbps` mesure la boucle locale entre
  AVPlayer et le moteur, pas la ligne. Null sur une session HLS : la mesure à
  côté continue d'y servir.
- **Sous-titres image** : encodés hors du thread principal. Une image finie trop
  tard est abandonnée. Leur position, déjà en fractions, était divisée une
  seconde fois par la taille du canevas : ils étaient peints larges d'un
  millième de l'image, donc invisibles. Le placement est passé en Dart, où il se
  teste, et suit le canevas quand le film est rogné de ses bandes.
- **Pistes** : traduites pour Dart une fois, pas à chaque instantané.

## Écarté

- **Segments d'une seconde.** Un peu mieux sur le banc du moteur (Mac), mais
  `vodStartsPromptly` veut 1,5 s en réserve et AVPlayer peut ne demander que le
  premier segment pendant l'attente. L'Apple TV y perdrait le départ rapide,
  mesuré de 2,6 à 0,5 s par un utilisateur du moteur. À essayer sur appareil.
- **Envoyer l'AV1 4K au serveur.** Le moteur le décode en logiciel sur toutes les
  Apple TV, les iPhone avant l'A17 Pro et les Mac M1 et M2. Rien ne montre
  aujourd'hui qu'ils ne le tiennent pas, et transcoder retirerait la lecture
  directe à ceux qui le tiennent. À décider sur une mesure.
- **`retainsSessionCacheAfterStop`** : le ticket change l'URL à chaque lecture.
- **`networkServiceType`** : un indice au système, sans effet mesuré.

## Conséquences

- Avec les octets partagés, un lecteur de sous-titres n'envoie plus de requête :
  il lit ce que la lecture a apporté. Une piste choisie en plein film peut
  mettre un instant à paraître si ces octets ne sont plus gardés.
- La réserve partagée tient au plus 64 Mo sur iPhone et Apple TV, 256 sur Mac.
- Deux fois plus de segments dans la playlist locale ; l'avance reste de 40 s.

## À valider sur appareil

Remux 4K (départ, reprise, saut loin), sous-titres PGS choisis au départ et en
plein film, film en 2,39 rogné avec des PGS, anime avec polices jointes, deux
pistes audio de même langue, passage à l'épisode suivant, qualité automatique sur
une ligne lente, retour de l'économiseur d'écran sur Apple TV.

## Retour arrière

`git revert` du commit, puis `dart run tool/sync_tvos.dart`.
