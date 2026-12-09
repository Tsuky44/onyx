# La chaîne CUDA de NVENC n'est plus écartée par le planificateur faute de chiffre

- **Statut :** accepté. Règle de choix confirmée par l'utilisateur le 2026-12-09 : « x264 d'abord ».
- **Date :** 2026-12-09
- **Portée :** `server/streaming/capacity/cost.go` (`referenceHardwareScale`, `decodeVariant`),
  `server/streaming/capacity/planner.go` (`recipeCost`), `planner_test.go` (le faux `nvenc` prend
  la surface `cuda`), `planner_cuda_test.go` (nouveau).
- **Corrige** l'[ADR du profil matériel et du planificateur](2026-11-25-tsuky-profil-materiel-et-planificateur.md)
  sans changer sa règle : x264 d'abord tant qu'il tient 1,5× avec de la marge, le circuit au-delà.
- **Complète** l'[ADR NVIDIA dans l'image de tout le monde](2026-12-08-fytroz-nvidia-dans-l-image-de-tout-le-monde.md) :
  l'image trouvait NVENC, mais aucune session ne le prenait.

## Contexte

Du 2026-12-07 au 2026-12-09, sur l'Unraid à Quadro P2200 (`VIDEO_ENCODER=auto`), le profil
voyait `h264_nvenc`, `hevc_nvenc` et l'essai `filters/cuda` réussi, mais les quatre sessions HLS
sont toutes parties en libx264 (« 3 recettes » au journal : les trois presets de x264). La carte
ne faisait que décoder, par le `-hwaccel auto` des sessions logicielles.

La cause est dans `recipeCost` :

1. `h264_nvenc` a la surface `cuda` ; l'essai `filters/cuda` ayant passé, sa recette prend la
   chaîne sur le circuit : décodage NVDEC et `scale_cuda`.
2. La mise à l'échelle `cuda` n'a de coût nulle part : le banc ne mesure que `scale_vaapi`, et la
   table de référence ne connaît que `sw` et `vaapi`. La recette était jetée sans un mot.
3. En mode forcé, NVENC étant le seul candidat, il ne restait que le repli libx264.

Les tests ne l'ont pas vu : leur faux NVENC n'avait pas de surface, donc jamais la chaîne CUDA.

Un second défaut était derrière : le décodage sur le circuit cherchait toujours la variante
`h264/vaapi` ou `hevc10/vaapi`, quelle que soit la surface. Sur une machine qui a aussi un iGPU
Intel (l'i7-10700K de l'Unraid a une UHD 630, `/dev/dri/renderD128` est passé au conteneur), la
chaîne CUDA aurait compté le décodeur VAAPI de l'iGPU.

## Décision

1. **Une référence pour la mise à l'échelle de tout circuit** (`referenceHardwareScale`, la valeur
   qu'avait `scale_vaapi`), comme les encodeurs matériels inconnus prennent déjà
   `referenceHardwareEncode`. La recette CUDA existe, marquée estimée.
2. **Le décodage sur le circuit est nommé par sa surface** (`decodeVariant` : `h264/cuda`,
   `hevc10/cuda`). Les noms `h264/cpu`, `hevc10/cpu`, `h264/vaapi`, `hevc10/vaapi` ne changent
   pas : les profils en cache restent lisibles et ne sont pas remesurés.
3. **La règle de choix ne change pas.** Sans `VIDEO_ENCODER`, x264 garde la meilleure image tant
   qu'il tient avec de la marge ; NVENC prend la session quand x264 ne suit plus. Rejoué sur le
   profil réel de l'Unraid : Dune 4K HDR au repos reste en x264 `veryfast` (4,5× prévu), le même
   film ralenti ×4 par la rétroaction part en NVENC (1,4× prévu, contre 0,9× pour x264
   `ultrafast`), un épisode 1080p reste en x264. Avec `VIDEO_ENCODER=auto`, toutes les sessions qui
   réencodent prennent NVENC.

### Écarté

- **Mesurer NVDEC et `scale_cuda` au banc.** Essayé sur la P2200 le 2026-12-09 avec les arguments
  des sessions : sur les 24 images du banc, le démarrage de CUDA pèse plus que le travail.
  `scale_cuda` prend 0,59 s contre 0,10 s pour le seul envoi, soit une prévision vers 0,5× en 4K ;
  NVDEC 0,32 s contre 0,07 s pour l'ouverture du périphérique. Ces chiffres auraient fait
  refuser la carte. La référence, marquée estimée, reste plus juste ; la rétroaction corrige la
  classe de la recette d'après les vraies sessions.
- **Préférer la carte dès qu'elle est là.** Proposé à l'utilisateur et écarté : sur l'i7, x264
  `veryfast` tient le 4K HDR à plus de 4× ; la chaîne CUDA avec le tone mapping zscale du processeur
  a tenu 1,1× à 1,5× sur un remux 4K HDR10, et 1,3× dans les sessions réelles du 2026-11-28
  (`hardware_tonemap.go`).

## Conséquences

- Le décodage d'une recette CUDA reste compté sur le processeur tant qu'il n'est pas mesuré : la
  prévision de NVENC est prudente d'environ un cœur sur un 4K HEVC.
- Avec `VIDEO_ENCODER=auto`, un serveur NVIDIA encode maintenant toutes ses sessions sur la carte :
  la chaîne CUDA (NVDEC, `scale_cuda`, NVENC) tourne réellement, derrière ses gardes de toujours
  (essai du démarrage, retrait pour tout le serveur si une session meurt avant son premier segment,
  `HARDWARE_FILTERS=off`).
- Sans `VIDEO_ENCODER`, un serveur qui a aussi `/dev/dri` peut prendre la chaîne VAAPI de l'iGPU
  plutôt que NVENC quand x264 ne suit plus : le planificateur prend la plus rapide.

## À vérifier sur une vraie machine

1. Unraid sans `VIDEO_ENCODER` : `encodeurs candidats` liste `h264_nvenc`, une session 4K HDR au
   repos garde `encodeur=libx264/veryfast` (« 4 recettes » ou plus, plus « 3 recettes »).
2. Une session qui rame (`vu pour … prévu`) repart en `décodage=cuda, échelle=cuda,
   encodeur=h264_nvenc`, et l'encodeur de la carte n'est plus à 0 %.
