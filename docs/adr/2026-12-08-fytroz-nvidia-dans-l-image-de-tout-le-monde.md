# NVIDIA n'a plus d'image à part : l'image amd64 de tous les tags porte NVENC

- **Statut :** accepté, à la demande de l'utilisateur (2026-12-08 : « il faut que ça soit pris
  nativement sans devoir mettre beta-nvidia »).
- **Date :** 2026-12-08
- **Portée :** `server/Dockerfile` (étapes `runtime-amd64`, `runtime-arm64` et `runtime`),
  `.github/workflows/server.yml` (entrée `variant` retirée), `.github/workflows/release.yml`,
  `docker-compose.yml`, `server/README.md`.
- **Contredit l'ADR [une image `-nvidia` pour les cartes NVIDIA](2026-11-27-fytroz-image-nvidia.md)**
  sur deux points : son premier « Écarté » (« passer l'image unique sous Ubuntu ») et son §4
  (`VIDEO_ENCODER=auto` réglé par l'image). Le reste de cette ADR tient : même étape
  `ffmpeg-nvidia`, mêmes paquets, même chaîne CUDA.

## Contexte

L'image `-nvidia` était une seconde image, à choisir. Un serveur passé de `:fytroz` à `:beta` le
2026-12-07 a perdu la carte sans que rien ne le dise, sinon le journal : `h264_nvenc n'est pas un
encodeur de ce serveur`, puis libx264 sur les seize threads de l'i7. La carte était pourtant passée
au conteneur (`runtime: nvidia`).

L'ADR du 2026-11-27 écartait l'image unique sous Ubuntu parce que « tous les serveurs en place
changeraient de FFmpeg et de pilotes VAAPI pour une carte que la plupart n'ont pas ». Deux choses ont
changé depuis :

1. **Le profil matériel** ([ADR de Tsuky du 2026-11-25](2026-11-25-tsuky-profil-materiel-et-planificateur.md))
   essaie, sans `VIDEO_ENCODER`, chaque encodeur dont le périphérique est passé au conteneur. Une
   image qui contient NVENC ne change donc rien à un serveur sans carte : l'essai n'est même pas
   lancé (`deviceFor`, `/dev/nvidia*` absent).
2. **L'image `-nvidia` a tourné du 2026-11-27 au 2026-12-07** sur le serveur de test à P2200 : son
   FFmpeg et sa base Ubuntu y ont fait leurs preuves.

## Décision

1. **Un tag, une image par architecture.** La dernière étape du Dockerfile est
   `FROM runtime-${TARGETARCH}` : amd64 prend l'étape Ubuntu (FFmpeg 8.1 de BtbN : NVENC, NVDEC,
   VAAPI, QSV, libplacebo, Vulkan), arm64 l'étape Alpine de toujours. BuildKit ne construit que les
   étapes de la plateforme visée. Une autre architecture n'a pas d'étape et le build échoue.
2. **Les pilotes VAAPI entrent dans l'image Ubuntu**, pour qu'un Intel ou un AMD passé par
   `/dev/dri` garde ce que l'image Alpine lui donnait : `intel-media-va-driver-non-free` (Intel GEN8
   et plus, dans la construction qui garde les noyaux non libres d'Intel), `i965-va-driver` (les
   Intel d'avant), `mesa-va-drivers` (AMD). Le Vulkan Intel et AMD vient de `mesa-vulkan-drivers`,
   déjà là pour lavapipe.
3. **L'image ne règle plus `VIDEO_ENCODER`.** `auto` forçait un seul encodeur pour toutes les
   sessions et court-circuitait le planificateur. Sans variable, la mesure trouve NVENC dès que
   `/dev/nvidia*` est là. Un serveur qui veut l'ancien comportement pose `VIDEO_ENCODER=auto`.
4. **`NVIDIA_VISIBLE_DEVICES=all` et `NVIDIA_DRIVER_CAPABILITIES` restent dans l'image** : il ne reste
   à l'opérateur que `runtime: nvidia`. Sans ce runtime, le Toolkit ne lit rien et ces variables sont
   inertes.
5. **Les tags `-nvidia` restent publiés, en alias de la même image** (`latest-nvidia`,
   `beta-nvidia`, `vX.Y.Z-nvidia`), pour les compose qui les suivent encore. L'entrée `variant` du
   workflow `Server` disparaît : il n'y a plus qu'une image.

### Écarté

- **Garder deux images et documenter mieux.** C'est ce qui a fait perdre la carte au serveur de
  test : le bon tag dépend d'un détail que rien ne vérifie.
- **Deux FFmpeg dans la même image**, Alpine et BtbN, le point d'entrée choisissant au démarrage :
  la taille des deux, et deux chemins à tester, pour éviter un changement de base qui a déjà fait ses
  preuves.

## Conséquences

- **Tous les serveurs amd64 changent de base et de FFmpeg** à la prochaine image : Ubuntu 24.04 et
  le FFmpeg de BtbN (branche 8.1, comme Alpine 3.24) à la place d'Alpine. L'image amd64 passe
  d'environ 570 Mo à environ 720 Mo, plus les pilotes VAAPI.
- Les serveurs arm64 ne changent pas.
- Un serveur amd64 sans carte ni `/dev/dri` encode comme avant, avec le libx264 et le libx265 du
  FFmpeg de BtbN au lieu de ceux d'Alpine.
- `publish-image.sh` et `publish-image.ps1` construisent pour amd64 sans cible : ils publient
  maintenant l'image Ubuntu, comme les workflows.
- Un compose qui suivait `beta-nvidia` ou `latest-nvidia` peut revenir à `beta` ou `latest` ;
  `VIDEO_ENCODER=auto` y reste valable mais n'est plus nécessaire.
