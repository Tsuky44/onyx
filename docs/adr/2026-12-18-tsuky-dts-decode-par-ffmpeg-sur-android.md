# ADR — Android : le DTS est toujours décodé par FFmpeg, jamais envoyé en passthrough

- **Statut :** accepté, non encore vérifié sur le Fire TV en panne
- **Date :** 2026-12-18
- **Portée :** `packages/onyx_player_android/android/src/main/kotlin/.../DtsThroughFfmpeg.kt`,
  la fabrique de rendus et `PASSTHROUGH_CANDIDATES` de `PlayerHost.kt`. Précise le point 5 de
  l'[ADR-0009](0009-lecteur-exoplayer-sur-android.md) (passthrough) pour le seul DTS.

## Contexte

Un épisode en DTS-HD MA 5.1 (MKV, H.264) se lit sans aucun son sur un Fire TV Stick, sans
erreur. Le même fichier a du son sous Windows (mpv) et sur un téléphone Android.

La différence entre le téléphone et le Fire TV est le chemin audio d'ExoPlayer :

- Le téléphone ne déclare aucun passthrough et n'a pas de décodeur DTS. `MediaCodecAudioRenderer`
  refuse la piste, et le rendu FFmpeg de NextLib la décode en PCM. Le son marche.
- Le Fire TV déclare le DTS en passthrough, d'après son réglage « Son surround » plutôt que
  d'après le téléviseur. ExoPlayer envoie alors la trame compressée à la sortie HDMI. Une piste
  DTS-HD MA d'un Matroska est étiquetée `A_DTS`, donc `audio/vnd.dts`, et même étiquetée HD,
  `AudioCapabilities` se rabat sur le DTS cœur. La sortie reçoit cœur et extension HD et ne rend
  rien. Certaines puces ont aussi un décodeur DTS dans `MediaCodecList` qui ne gère pas
  l'extension HD.

## Décision

Sur Android, le DTS (`audio/vnd.dts`, `audio/vnd.dts.hd`) passe toujours par le FFmpeg de
NextLib :

1. le puits audio refuse le DTS compressé (`ForwardingAudioSink`), donc pas de passthrough ;
2. le `MediaCodecSelector` ne propose aucun décodeur de la puce pour le DTS ;
3. `deviceCapabilities` n'annonce plus le DTS en passthrough.

La lecture reste en Direct Play : aucun transcodage serveur. Les formats Dolby (Atmos en
passthrough compris) et le TrueHD gardent le passthrough et les décodeurs de la puce.

Option écartée : limiter la règle aux appareils Amazon. Un test sur la marque ne couvre pas les
autres boîtiers qui déclarent mal leur sortie, et il ne protège pas d'un décodeur DTS bancal.

## Conséquences

- Le DTS a du son partout où l'app tourne, comme sur le téléphone.
- FFmpeg (`dca`) décode le DTS-HD MA sans perte. Derrière un ampli, le 5.1 ou le 7.1 arrive en
  PCM multicanal, identique à ce que l'ampli aurait décodé. Seuls les objets DTS:X se réduisent à
  leur lit de canaux.
- Le décodage DTS coûte un peu de processeur au boîtier : c'est déjà ce que fait le téléphone.
- `DtsThroughFfmpegTest` épingle la règle. Une montée de NextLib doit garder `audio/vnd.dts` et
  `audio/vnd.dts.hd` dans sa table FFmpeg.
