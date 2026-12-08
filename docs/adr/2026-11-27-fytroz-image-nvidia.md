# Une image `-nvidia` pour les cartes NVIDIA, et l'image y reste sur la carte

> Contredit en partie par [NVIDIA n'a plus d'image à part](2026-12-08-fytroz-nvidia-dans-l-image-de-tout-le-monde.md) :
> l'étape Ubuntu est l'image amd64 de tous les tags, `-nvidia` n'est plus qu'un alias, et l'image ne
> règle plus `VIDEO_ENCODER`.

- **Statut :** accepté, à la demande de l'utilisateur (2026-11-27 : « fais en sorte de prendre en
  compte les cartes graphiques, j'ai une P2200 dans mon serveur »). **Vu au démarrage sur une
  Quadro P2200** le soir même (Unraid, pilote 580.196.07, image `:fytroz`) : `video encoder
  h264_nvenc (hardware=true)`, `cuda decodes HEVC 10-bit`, `hardware filters on (cuda)`, puis
  `Vulkan devices seen: 0: Quadro P2200 (discrete), 1: llvmpipe` et `libplacebo renders on Quadro
  P2200`. Une première lecture (remux 4K HDR10 à 71,3 Mbit/s vers 1080p tone mappé) a donné une
  image que l'utilisateur juge très bonne, à 1,3× puis **2,2× à 2,6×** sur les sessions suivantes
  (§19), fluides au navigateur comme au téléphone. Le tone mapping sur
  la carte (« Le tone mapping sur la carte », 2026-11-28) tient 3,0-3,9× au banc sur la même
  carte, mais **0,5-0,7× dans les premières vraies sessions, avec une lecture hachée** : il est
  désactivé par défaut (`HARDWARE_TONEMAP=on` pour l'essayer) tant que la cause n'est pas trouvée.
- **Date :** 2026-11-27
- **Portée :** `server/Dockerfile` (étapes `ffmpeg-nvidia` et `nvidia`),
  `server/docker-entrypoint.sh` (`su-exec` ou `gosu`), `server/streaming/encoder.go` (`-forced-idr`,
  `surface: "cuda"`, `surfaceArgs`, `surfaceToneMap`), `hardware_filters.go` (`hardwareDecodeArgs`,
  `hardwareUploadFilter`, `usesHardwareFilters`), `hardware_tonemap.go` (nouveau), `ffmpeg.go`
  (`-pix_fmt`, `TranscodeOptions.HardwareToneMap`), `session.go` (`watch`), `handler.go`,
  `vulkan_device.go` (liste au journal), `.github/workflows/server.yml` et `release.yml` (tags
  `-nvidia`, entrée `variant`), `server/README.md`, `README.md`.
- **Précise** l'[ADR-0023](0023-encodeur-materiel-optionnel.md) et **prolonge**
  [la chaîne VAAPI ne ramène plus le 4K en mémoire](2026-11-25-fytroz-la-chaine-vaapi-ne-ramene-plus-le-4k-en-memoire.md),
  dont la chaîne matérielle sert maintenant aussi NVENC.

## Contexte

`h264_nvenc` et `hevc_nvenc` sont pilotés par le serveur depuis l'ADR-0023, mais l'image Docker ne
pouvait pas s'en servir, pour deux raisons indépendantes :

1. **Le FFmpeg d'Alpine n'a pas NVENC.** Son APKBUILD (3.24, FFmpeg 8.1.3) n'a ni `ffnvcodec` ni
   `--enable-nvenc` : `VIDEO_ENCODER=h264_nvenc` y répond « Unknown encoder » et retombe sur
   libx264.
2. **musl ne charge pas le pilote.** Les bibliothèques que le NVIDIA Container Toolkit injecte dans
   le conteneur (`libcuda.so.1`, `libnvidia-encode.so.1`, `libnvcuvid.so.1`) sont compilées pour la
   glibc. Recompiler FFmpeg sous Alpine ne suffirait donc pas.

Et une fois NVENC joignable, `-hwaccel auto` ramènerait chaque image décodée en mémoire avant la
mise à l'échelle logicielle : le défaut que l'ADR du 2026-11-25 a retiré à VAAPI.

## Décision

### L'image

1. **Une seconde image, pas une nouvelle base.** `docker build --target nvidia` produit une variante
   Ubuntu 24.04 ; l'image Alpine reste la dernière étape du Dockerfile, donc celle d'un `docker
   build` sans cible, et ne change pas. Les tags sont ceux de l'image Alpine suivis de `-nvidia`
   (`latest-nvidia`, `v1.4-nvidia`), publiés par les deux workflows. amd64 seulement. Le workflow
   `Server` a une entrée `variant` : avec `nvidia`, seule cette image est construite et c'est elle
   que porte le tag demandé, sans suffixe (`fytroz`, pour une branche dont le serveur de test a
   une carte). `latest` y est refusé : c'est le tag du compose de tout le monde, publié aussi pour
   arm64.
2. **Le FFmpeg 8.1 de BtbN, en `gpl-shared`.** La même branche que celui d'Alpine 3.24, avec NVENC,
   NVDEC, `scale_cuda`, libplacebo et Vulkan, lié à la seule glibc. `gpl-shared` plutôt que la
   construction statique : `ffmpeg` et `ffprobe` y partagent leurs `libav*` (205 Mo contre 350).
   L'adresse suit `latest` de la branche 8.1 : BtbN ne garde ses constructions datées que 14 jours
   (ou la dernière du mois), une adresse figée casserait le build. `FFMPEG_NVIDIA_URL` la remplace.
3. **`libva`, `libva-drm`, `libva-x11` et `libdrm` sont installées, bien qu'inutiles à NVIDIA.** Ce
   FFmpeg les ouvre à la demande par des amorces qui **arrêtent le processus** (`abort`) quand le
   fichier manque. Or `-hwaccel auto` essaie VAAPI dès que CUDA ne répond pas. Mesuré : sans ces
   bibliothèques, toute session d'un hôte où la carte n'est pas visible mourait sur
   `libva-drm.so.2: cannot open shared object file`. Avec elles, l'essai échoue proprement et le
   décodage reste logiciel.
   **3 bis. `libegl1` est installée pour le Vulkan de la carte.** Le pilote Vulkan de NVIDIA
   (`libGLX_nvidia.so.0`, que le Toolkit monte avec son manifeste) charge `libEGL.so.1` à la
   demande. Sans elle : `Could not get 'vkCreateInstance' via 'vk_icdGetInstanceProcAddr' for ICD
   libGLX_nvidia.so.0`, aucun périphérique NVIDIA dans la liste, et libplacebo sur le rendu
   logiciel. Lu sur la P2200 avec `LD_DEBUG=files` : c'est la seule bibliothèque que le pilote
   demande ainsi, ses dépendances directes étaient toutes là.
4. **L'image règle `VIDEO_ENCODER=auto`.** L'ADR-0023 veut que le matériel soit un choix de
   l'opérateur : prendre l'image `-nvidia` est ce choix. Sans carte visible, l'essai du démarrage
   échoue et le journal dit que libx264 est pris.
5. **L'image règle `NVIDIA_VISIBLE_DEVICES=all` et
   `NVIDIA_DRIVER_CAPABILITIES=compute,video,utility,graphics`**, que le Toolkit lit : il ne reste
   à l'opérateur que `runtime: nvidia` (sur Unraid : `--runtime=nvidia` et le plugin Nvidia-Driver).
   `graphics` apporte le Vulkan de la carte : la course de `vulkan_device.go` (ADR du 2026-11-25)
   l'essaie contre le Vulkan logiciel pour le Dolby Vision profil 5 et garde le plus rapide.
6. **`gosu` à la place de `su-exec`** dans cette image : Ubuntu ne fournit pas `su-exec`, les deux
   prennent `uid:gid commande`, et `docker-entrypoint.sh` prend celui qu'il trouve.

### Les commandes

7. **NVENC force des IDR.** `-force_key_frames` ne donne chez NVENC qu'une image I ordinaire sans
   `-forced-idr 1` ; un segment HLS doit commencer sur une IDR pour se décoder seul. Ajouté aux
   réglages de `h264_nvenc`, que `hevc_nvenc` reprend.
8. **`h264_nvenc` a une surface, `cuda`.** La chaîne matérielle écrite pour VAAPI le sert telle
   quelle : `-hwaccel cuda -hwaccel_output_format cuda`, `scale_cuda`, et pour une source HDR la
   descente à la taille du barreau, le tone mapping zscale, puis le renvoi. Les options de
   `scale_cuda` que la chaîne emploie (`force_original_aspect_ratio`, `force_divisible_by`,
   `format`) sont lues dans les sources de FFmpeg 8.1.
9. **Le périphérique CUDA n'est ouvert que pour ces sessions** (`surfaceArgs` :
   `-init_hw_device cuda=gpu -filter_hw_device gpu`), pas dans `deviceArgs`. NVENC encode sans
   périphérique nommé ; le nommer partout en ferait le périphérique des filtres d'une session
   libplacebo, qui veut Vulkan (ADR-0060).
10. **`-threads 4 -extra_hw_frames 4` sur ce décodage.** NVDEC n'ouvre pas un décodeur de plus de
    32 surfaces, et FFmpeg en demande le DPB du flux, cinq de marge fixe, une par thread de
    décodage, plus `-extra_hw_frames` (`nvdec.c`, `decode.c`). La première version passait
    `-extra_hw_frames 8` seul : sur la P2200, `cuvidCreateDecoder failed ->
    CUDA_ERROR_INVALID_VALUE` dès la source d'essai, et le journal disait à tort que la carte ne
    décode pas le HEVC 10 bits. Avec ces deux réglages, la même carte l'a décodé. Cause lue dans
    les sources : 16 threads de décodage
    par défaut et 8 images de marge font 29 surfaces avant le DPB. Quatre threads suffisent,
    puisque la carte décode et qu'ils ne servent qu'au repli logiciel ; au pire, un DPB HEVC de
    17 donne 17+5+4+4 = 30. La marge reste nécessaire : quand la source est déjà à la taille et au
    format du barreau, `scale_cuda` laisse passer les images du décodeur, et NVENC en retient au
    moins quatre (`nb_surfaces`, `nvenc.c`). Épinglé par
    `TestCUDADecoderStaysUnderTheNVDECSurfaceLimit`.
11. **La chaîne matérielle sort toujours une image du périphérique.** NVENC n'a pas de filtre
    d'envoi à lui : `hardwareUploadFilter` lui donne `format=nv12,hwupload` après le tone mapping,
    et `-pix_fmt` n'est plus passé quand la chaîne matérielle est prise (une conversion logicielle
    depuis une image CUDA est refusée par FFmpeg).
12. **Une session libplacebo ne prend pas la chaîne matérielle.** Avec VAAPI, l'encodeur d'une
    telle session redevenait déjà logiciel ; NVENC reste, puisqu'il prend des images logicielles,
    et c'est `usesHardwareFilters` qui s'efface. Sans cela, libplacebo se retrouvait au milieu
    d'une chaîne CUDA : trouvé par `TestCUDALeavesTheFilterDeviceToLibplacebo`.

Les trois gardes de la chaîne VAAPI valent pour CUDA : l'essai du démarrage par la commande d'une
session, `HARDWARE_FILTERS=off`, et le retrait pour tout le serveur si une session meurt avec elle
avant son premier segment.

### Le tone mapping sur la carte (2026-11-28)

La première lecture tenait 1,3×. Un banc sur la P2200 et l'i7-10700K du serveur, 30 s du même
remux 4K HDR10 à 71 Mbit/s vers 1080p, a isolé chaque étape :

| Étape | Vitesse | Processeur |
|---|---|---|
| Décodage logiciel, 16 threads | 1,3× | 3,6 cœurs |
| Carte de bout en bout, sans tone mapping | **7,2×** | au repos |
| Décodage carte + tone mapping zscale | 1,6× | 3,5 cœurs |
| Chaîne de la session (zscale) | 1,1× à 1,5× | 3,5 cœurs |
| Son seul, quatre pistes vers AAC | 13,6× | |

Pendant la chaîne de la session, la carte attendait : décodeur à 22 %, encodeur à 10-14 %. Le
goulot était le tone mapping logiciel, pas le réglage des quatre threads du §10 (NVDEC décode bien
ce fichier).

13. **libplacebo fait le tone mapping sur la carte, à la place de zscale**
    (`hardware_tonemap.go`, `VideoEncoder.surfaceToneMap`). La chaîne devient : tête,
    `scale_cuda=…:format=p010le`, `hwdownload`, `format=p010le`, libplacebo, `format=nv12,hwupload`.
    Même banc : **3,0× à 3,9×**, et quatre secondes de processeur pour trente secondes de film au
    lieu de soixante-sept. La carte travaille : décodeur à 69 %, encodeur à 38 %.
14. **L'image redescend toujours une fois, à la taille du barreau.** Ce FFmpeg ne sait pas faire
    autrement : avec CUDA comme périphérique des filtres, libplacebo n'accepte pas d'images Vulkan
    en entrée (`vf_libplacebo.c` : sans périphérique Vulkan, `have_hwdevice` reste faux), et
    `hwupload` vers Vulkan ne prend pas d'images CUDA (`hwcontext_vulkan.c` : CUDA n'est pas dans
    ses formats d'entrée). Trois chaînes sans redescente ont été essayées sur la carte, les trois
    ont échoué. En revanche, sans périphérique Vulkan nommé, libplacebo crée le sien sur la carte
    et prend des images logicielles. Faire aussi la mise à l'échelle dans libplacebo, depuis
    l'image 4K redescendue, ne tient que 2,0×.
15. **La courbe est `st2094-40`, saturation 0,85**, pas le `hable` du Dolby Vision. Mesuré contre
    l'image de la chaîne zscale, celle que l'utilisateur avait validée, sur six moments du film :

    | Courbe libplacebo | Luminance moyenne | Saturation | PSNR moyen |
    |---|---|---|---|
    | `st2094-40`, saturation 0,85 | +3 % | +4 % | **39,0 dB** |
    | `st2094-40` | +2,5 % | +22 % | 37,8 dB |
    | `bt.2390` | −1,9 % | +16 % | 35,9 dB |
    | `spline` | −9,1 % | +1 % | 34,3 dB |
    | `hable` | −10,6 % | −4 % | 32,6 dB |

    `hable` assombrit jusqu'à 35 % dans les ombres. Avec le réglage retenu les ombres sont
    identiques à la référence et les hautes lumières un peu plus claires ; l'utilisateur ne voit
    pas de différence et a retenu ce réglage. Sortie en `nv12` : la sortie `yuv420p` est tombée à
    1,5× sur un passage. Un cache de shaders n'apporte rien de mesurable.
16. **Une source HDR déjà à la taille du barreau prend maintenant la chaîne matérielle** quand ce
    tone mapping est disponible : c'est lui qui coûtait, pas la mise à l'échelle.
17. **Deux gardes** : l'essai du démarrage par la commande d'une session
    (`Streaming: tone mapping on the device`), et le retrait pour tout le serveur si une session
    meurt avec lui avant son premier segment. Dans les deux cas la chaîne matérielle reste, avec le
    tone mapping zscale. Le Dolby Vision profil 5 n'est pas concerné : il garde son libplacebo à
    lui.
18. **Désactivé par défaut, `HARDWARE_TONEMAP=on` pour l'essayer.** Les premières vraies sessions
    (même carte, même film, le 2026-11-28) n'ont pas tenu ce que le banc promettait : cinq
    sessions de suite à 0,5-0,7×, à 1080p comme à 360p, le lecteur en automatique changeant de
    barreau toutes les cinq secondes, et la lecture hachée même à barreau fixe. La chaîne zscale
    tenait 1,3× sans accroc sur ce film. Vérifié depuis : la commande d'une session est bien celle
    du banc, plus le son et le multiplexage HLS, et le flux qu'elle produit a les mêmes durées de
    segment et les mêmes horodatages qu'avec zscale. **Ce qui la ralentit dans une session et pas
    au banc n'est pas trouvé.** La lenteur ne dépend pas de la résolution, ce qui désigne une
    étape de coût constant (décodage, démarrage de la commande) plutôt que le tone mapping
    lui-même ; c'est une piste, pas un constat.
19. **Le banc sous-estimait la chaîne zscale.** Relevé ensuite sur de vraies sessions, même film,
    serveur au calme (commande, temps processeur et charge de la carte lus pendant la lecture) :

    | Session réelle, chaîne zscale | Vitesse | Processeur | Décodeur de la carte |
    |---|---|---|---|
    | 1080p · 10 Mbit/s (navigateur, téléphone) | 2,4× à 2,6× | 8 à 10 cœurs | 30 à 40 % |
    | 1080p · 6 Mbit/s (Auto, navigateur) | 2,2× | 8 cœurs | 30 % |
    | 480p | 4,0× | 2 cœurs | 75 à 100 % |

    Le banc donnait 1,1× à 1,5× pour la même chaîne, avec 3 cœurs occupés seulement : l'écart
    n'est pas expliqué. Le gain du tone mapping sur la carte n'est donc pas « 3× au lieu de 1,3× »
    mais surtout huit à dix cœurs rendus, à vitesse voisine ; il compterait sur un serveur dont le
    processeur est pris ailleurs. À 480p c'est le décodeur de la carte qui plafonne, vers 4× sur un
    flux à 71 Mbit/s. Sur ces sessions la lecture est fluide au navigateur comme au téléphone, en
    débit fixe et en Auto, qui ne change plus de barreau.

Épinglé par `server/streaming/hardware_tonemap_test.go`.

### Écarté

- **Passer l'image unique sous Ubuntu.** Tous les serveurs en place changeraient de FFmpeg et de
  pilotes VAAPI pour une carte que la plupart n'ont pas.
- **`gcompat` sous Alpine** pour charger le pilote glibc : non pris en charge par NVIDIA, et le
  FFmpeg d'Alpine n'a de toute façon pas NVENC.
- **jellyfin-ffmpeg** : une branche 7.1 quand le serveur est écrit et testé contre la 8.1.
- **`tonemap_cuda`** : ce FFmpeg ne l'a pas. **`tonemap_opencl`** : un troisième type de
  périphérique à ouvrir et à faire cohabiter avec CUDA, pour une image à revalider elle aussi.

## Vérifié

Dans une réplique locale de l'étape `nvidia` (mêmes paquets, même FFmpeg, n8.1.3), **sans carte** :

- `go test ./...` du serveur, vert avec le FFmpeg de l'image, tests d'intégration compris ;
- `-hwaccel auto` sur une source HEVC 10 bits : CUDA puis VAAPI échouent, la session encode ;
- libplacebo sur le Vulkan logiciel (le chemin Dolby Vision profil 5) ;
- démarrage avec `PUID=99` : le serveur tourne sous ce compte par `gosu`, le journal dit
  `VIDEO_ENCODER=auto found no working hardware encoder, using libx264`, `/api/ping` répond.

Épinglé par `server/streaming/hardware_filters_cuda_test.go` et
`TestNVENCForcesIDRAtSegmentBoundaries`.

## Ouvert

- **La course de libplacebo se joue de peu** sur la P2200 : 994 ms pour la carte, 1,121 s pour le
  rendu logiciel, sur une seconde de 720p où l'ouverture du périphérique pèse lourd. La carte est
  retenue ; ce qu'elle rapporte sur un vrai Dolby Vision profil 5 en 4K reste à mesurer.
  Écarté en chemin : `NVIDIA_DRIVER_CAPABILITIES=all` ne changeait rien, la capacité `graphics`
  suffisait à monter le manifeste et les bibliothèques ; il manquait `libEGL.so.1` (§3 bis).
- **Un circuit Intel n'est plus visible une fois la carte en place** sur cette machine :
  `/dev/dri` n'y montre qu'une carte, celle de NVIDIA. C'est le réglage de l'hôte, pas de l'image.
- **`ERROR: driverInitFileInfo 599 result=11`** en tête du journal, avant la première ligne du
  serveur : pas écrit par ce code, origine non identifiée, sans effet sur NVENC ni NVDEC.
- Les sessions à filtres logiciels gardent `-hwaccel auto` et les threads par défaut : sur un
  processeur à 16 threads, NVDEC peut y refuser un flux à grand DPB et laisser le décodage aux
  cœurs.

## À vérifier sur un serveur NVIDIA

Les lignes du démarrage sont vues (voir « Statut »). Restent, sur de vraies lectures :

1. Pourquoi le tone mapping sur la carte tient 3× au banc et 0,7× en session (§18) : relever,
   pendant une lecture avec `HARDWARE_TONEMAP=on`, la commande réelle de FFmpeg, son temps
   processeur, la charge de la carte et le rythme des segments.
2. Sur un Dolby Vision profil 5 : la même ligne, avec libplacebo sur la carte.
3. Une source déjà en 1080p SDR, le cas du §10 : la session ne meurt pas sur
   `No decoder surfaces left`.
4. Les segments font la durée demandée (`TestHardwareEncodersProduceAlignedSegments` n'a jamais vu
   de NVENC).

## Conséquences

- **Pilote NVIDIA 570 ou plus récent sur l'hôte** : ce FFmpeg parle l'API du Video Codec SDK 13.0.
  Un pilote plus ancien fait échouer l'essai du démarrage, et le serveur reste sur libx264 en le
  disant.
- Par défaut, le tone mapping d'une source HDR10 ou HLG reste celui du processeur, sur une image
  déjà réduite : 2,2× à 2,6× en 1080p sur un remux 4K à 71 Mbit/s, pour huit à dix cœurs occupés
  (§19). Avec `HARDWARE_TONEMAP=on` il passe par
  libplacebo sur la carte, avec une image légèrement différente (hautes lumières un peu plus
  claires) et le défaut de vitesse en session décrit au §18. Le Dolby Vision profil 5 garde le
  décodage logiciel et son propre libplacebo.
- L'image pèse environ 630 Mo : Ubuntu, Mesa (lavapipe, LLVM) et FFmpeg.
- Deux listes de paquets à tenir, et la sonde de santé et le point d'entrée écrits deux fois dans
  le Dockerfile.
- `publish-image.sh` et `publish-image.ps1` ne publient que l'image Alpine : la variante sort des
  workflows.
