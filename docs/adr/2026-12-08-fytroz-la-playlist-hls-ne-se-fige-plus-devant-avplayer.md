# La playlist HLS ne se fige plus devant AVPlayer

- **Statut :** accepté. Couvert par des tests qui simulent une session de bout en bout (encodeur,
  bridage, lecteur qui relit la playlist) et qui échouent avec le comportement d'avant ; suite
  `streaming` verte sous Linux. **Pas encore vu sur l'Apple TV.**
- **Date :** 2026-12-08
- **Portée :** `server/streaming/session_live_edge.go` (nouveau), `server/streaming/session.go`
  (`throttleStepWith`), `server/streaming/handler.go` (playlists de variante),
  `app/lib/screens/player/playback/playback_session.dart` (`PlaybackFailure.undecodable`),
  `app/lib/screens/player/hooks/player_controller_rescue.dart`.
- **Prolonge** l'[ADR-0033](0033-sessions-hls-bornees.md) (sessions bornées) et le bridage
  juste-à-temps de `session.go`.

## Contexte

Sur l'Apple TV, Dune (media 14909) transcodé en 1080p H.264 s'arrêtait après six à sept minutes,
et après environ une minute de pause, sur « La lecture ne démarre pas. Cet appareil ne sait pas
décoder ce fichier, et le transcodage n'a pas pris le relais ». Le serveur ne journalisait aucune
erreur : les sessions étaient détruites par le client (DELETE), juste avant un retour à l'accueil
(`ContinueWatching` relu dans la même seconde), puis rouvertes par l'utilisateur à la seconde
atteinte.

La cause est la rencontre de deux règles :

1. **Une playlist de session est de type EVENT**, sans ENDLIST tant que FFmpeg tourne. AVPlayer la
   lit comme du direct : il la relit toutes les une à deux secondes et abandonne l'élément si elle
   n'a pas grossi depuis une fois et demie la durée cible, trois secondes pour des segments de
   deux (CoreMedia -12888, déduit des durées : le journal du client ne l'a pas encore confirmé).
   AetherEngine le rapporte en `nativeItemFailed`, traduit `unsupported`.
2. **Le bridage arrête FFmpeg (SIGSTOP) à 32 s d'avance sur le dernier segment demandé.** Tant
   qu'AVPlayer remplit son tampon, il demande chaque segment dès qu'il paraît : l'avance ne se
   prend jamais. Une fois le tampon plein, il ne demande plus rien, FFmpeg s'arrête 32 s plus
   loin, et la playlist ne bouge plus.

Les durées collent : encodé à 1,7×, le tampon se remplit de 0,7 s par seconde en lecture (plein
au bout de six à sept minutes) et de 1,7 s par seconde en pause (plein en une minute environ). La
session qui a tenu dix-huit minutes est celle dont l'encodeur est tombé à 1,0× : le tampon ne se
remplissait plus.

Côté app, une panne `unsupported` après la première image sautait la réouverture
(`PlaybackRescue.noteFailure(undecodable: true)`) pour le transcodage, qui ne s'applique pas à une
source déjà transcodée, puis allait à l'écran d'échec.

Le transcodage lui-même est justifié : `client does not decode hevc` vient de
`VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)`, faux sur la puce A8 de l'Apple TV HD
(ADR 2026-11-23-fytroz-demarrage-du-lecteur-apple-tv). Une Apple TV 4K déclare `hevc` et lit ce
film en Direct Play.

## Décision

1. **Une fois que le lecteur a 32 s d'avance dans ce qu'il voit, et tant qu'il relit la playlist,
   elle lui est servie coupée, et chaque segment y paraît quand la durée du précédent s'est
   écoulée.** La playlist grossit au rythme de la lecture, sans à-coup, et FFmpeg garde sa réserve
   de 32 s au-delà de ce qui est dévoilé. En lecture, l'avance reste constante ; en pause, elle
   grandit d'une seconde par seconde.
2. **La coupe se fait au temps, d'après les `#EXTINF` de la playlist vidéo**, et vaut pour toutes
   les playlists de variante, pistes audio comprises : la vidéo recopiée suit les GOP de la
   source, l'audio garde ses segments de deux secondes. Une playlist coupée perd son ENDLIST.
3. **Un plafond de quinze minutes d'avance dévoilée** (`liveMaxAhead`), la pause après laquelle
   l'app ferme d'elle-même le lecteur (`PlayerDozeGuard.longPause`). Au-delà, la playlist se fige
   comme avant.
4. **Sans lecteur à l'écoute** (aucune playlist relue depuis dix secondes), le bridage est celui
   d'avant, au segment près.
5. **Côté app, une panne `unsupported` d'une source déjà transcodée n'est pas un fichier
   indécodable** (`PlaybackFailure.undecodable(transcoded:)`) : le rattrapage rouvre la session à
   la seconde atteinte. C'est le filet pour ce que le serveur ne couvre pas : un serveur d'avant ce
   changement, une pause au-delà du plafond, toute autre raison qu'aurait AVPlayer de lâcher.

### Écarté

- **Tenir FFmpeg au rythme de la lecture** (le relancer pour un segment, l'arrêter aussitôt) :
  première version. Un encodeur rapide écrit plusieurs segments entre deux tics du bridage, et une
  recopie des segments de la longueur des GOP : la simulation laissait des trous de six secondes
  à 20×. Les durées annoncées, elles, sont exactes dans tous les cas.
- **Une playlist VOD complète dès le départ**, comme Jellyfin : AVPlayer ne relirait plus rien.
  Il faudrait des segments de durée prévisible, ce que la recopie n'a pas, et servir un saut
  arbitraire dans le film. Trop gros pour un correctif.
- **Laisser FFmpeg courir tant que la playlist est relue** : le tampon d'AVPlayer plein, l'avance
  grandit à 0,7 s par seconde jusqu'au plafond, et la playlist s'y fige en pleine lecture.

## Conséquences

- Une pause coûte désormais du calcul : l'encodeur tourne au rythme de la lecture, jusqu'à
  quinze minutes, et le disque garde ces quinze minutes de segments (environ 1,3 Go à 12 Mbit/s).
- Tous les lecteurs HLS (hls.js, ExoPlayer, mpv) voient la même playlist dévoilée au rythme de la
  lecture une fois leur avance prise. Leur tampon reste à 32 s au moins.
- L'avance que `Health` rapporte compte la réserve cachée : elle monte jusqu'à 64 s en lecture
  tamponnée, au lieu de 32.

## À vérifier sur l'Apple TV

1. Dune transcodé, une demi-heure d'un seul tenant : aucune coupure.
2. Pause de cinq minutes puis lecture : reprise sans écran d'échec.
3. Journal de lecture : plus de `Player: panne en cours de lecture — PlaybackFailure(unsupported`.
