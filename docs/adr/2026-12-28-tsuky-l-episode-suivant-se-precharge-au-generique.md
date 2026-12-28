# L'épisode suivant se précharge au générique

- **Statut** : Accepté
- **Date** : 2026-12-28
- **Portée** : `app/lib/screens/player/hooks/prepared_playback.dart`,
  `player_controller_standby.dart`, `app/lib/screens/player/playback/*_standby.dart`,
  `packages/onyx_player_android` (`HeadPreload.kt`)

## Contexte

Pendant les huit secondes du compte à rebours, rien ne se chargeait : ticket,
moteur, ouverture du fichier et tampon commençaient une fois l'écran suivant
ouvert. L'attente tombait entre deux épisodes, là où elle se voit le plus.

Ouvrir partout un second lecteur était exclu : beaucoup de téléviseurs n'ont
qu'un décodeur 4K, et une seconde sortie audio en passthrough peut couper celle
qui joue. Le préchargement ne doit pas non plus remplir la mémoire.

## Décision

Au générique (ou à trente secondes de la fin quand personne ne le connaît),
la lecture en cours prépare la suivante, si elle a elle-même dix secondes
d'avance. Le lecteur suivant reprend ce qui est prêt.

- **Partout** : le ticket (qui réveille le disque du serveur) et les pistes.
- **mpv (Windows)** : le fichier ouvert en pause dans un second moteur, cache
  bridé à dix secondes et 32 Mo ; il retrouve sa taille à la reprise.
- **ExoPlayer (Android, Android TV)** : des octets seulement, début et index du
  fichier, 12 Mo sur un boîtier et 24 sur un téléphone. Le remplissage s'arrête
  s'il reste moins de 64 Mo au tas Java. Aucun décodeur n'est pris.
- **AetherEngine (iPhone, Mac, Apple TV)** : des octets seulement, le début et
  l'index, avec le même budget (`AetherEngine.prewarm`). Ajouté le jour même,
  voir [AetherEngine 7.87](2026-12-28-tsuky-aetherengine-7-87.md).
- **LG, Samsung, web** : ni moteur ni octets.

Rien n'est ouvert d'avance si la lecture en cours est transcodée, si l'épisode
suivant devra l'être, ou s'il est en Dolby Vision profil 5. Revenir avant le
générique, quitter ou choisir un autre épisode rend tout au même instant. Tout
échec retombe sur l'ouverture ordinaire.

## Conséquences

- Mesuré sous Windows (4K à 40 Mbit/s, 150 ms par requête) : de 780-850 ms à
  73-78 ms entre l'ouverture et l'image qui avance.
- La mémoire de l'app y monte de 180 à 290 Mo pendant le générique d'un 4K :
  les images décodées du second moteur, pas son cache.
- Sur Android restent la préparation du décodeur et de la surface.
- `PlaybackSession` ne change pas : l'avance est un port à part,
  `EngineStandby`.
