# Une lecture ne sature plus le serveur

- **Statut :** accepté. Couvert par des tests (admission, simulation d'une pause, purge) ; pas
  encore vu sur la prod.
- **Date :** 2026-12-12
- **Portée :** `server/streaming/admission.go`, `server/streaming/workspace_pressure.go` (nouveau),
  `server/streaming/session.go` (`throttle`, `throttleStepWith`, `purgeBehind`).
- **Contredit l'ADR** [budget et admission](2026-11-25-tsuky-budget-et-admission.md) (§2) : un choix
  manuel n'est plus servi tel quel quand le serveur prévoit qu'il ne suivra pas la lecture.
- **Complète l'ADR** [la playlist ne se fige plus](2026-12-08-fytroz-la-playlist-hls-ne-se-fige-plus-devant-avplayer.md)
  et l'[ADR-0033](0033-sessions-hls-bornees.md) : l'avance d'une pause est aussi bornée par la place.

## Contexte

Le 2026-12-12, sur l'i7 de fytroz, un film 4K HDR a été ouvert en `2160p-40m`, choisi à la main.

1. Le planificateur prévoyait 0,87× (11 cœurs, encodeur à 113 %). Le barreau a été servi tel quel
   (`too_heavy`) et la session a tenu 0,80× : elle ne pouvait que saccader, en prenant la machine.
2. L'espace de travail (3 Go en mémoire) s'est rempli en quatorze minutes. 350 segments étaient
   écrits et aucun n'était effacé. L'explication la plus probable est une pause : le lecteur relit sa
   playlist, et l'encodeur prend alors jusqu'à quinze minutes d'avance, soit 4,5 Go à 40 Mbit/s.
   Une diffusion (`purge` absent) aurait le même effet ; les journaux ne les départagent pas.
3. Une fois l'espace plein, FFmpeg a continué en écrivant des segments et des playlists vides, sans
   une ligne au journal. `HLS_MIN_FREE_MB` n'était regardé qu'à l'ouverture d'une session.

## Décision

1. **Un choix manuel prévu sous 1× descend comme l'Auto**, au plus haut barreau qui tient 1,3×, sinon
   au plus rapide qui suit la lecture. La réponse le dit avec les champs existants
   (`capacity_warning: degraded`, `requested_quality`). Entre 1× et 1,3×, le choix reste servi tel
   quel (`too_heavy`) : il suit la lecture.
2. **L'espace libre est relu à chaque tic du bridage**, avec deux seuils tirés de `HLS_MIN_FREE_MB` :
   - sous **une fois et demie**, l'encodeur revient au juste-à-temps (32 s d'avance sur le dernier
     segment demandé), et une session qui gardait tout ne garde plus que `HLS_RETAIN_MINUTES`. Le
     seuil est au-dessus de celui de l'ouverture, pour qu'un lecteur en pause ne fasse pas refuser la
     session qu'il rouvre lui-même ;
   - sous **un quart**, l'encodeur s'arrête et il ne reste qu'une minute derrière la lecture, jusqu'à
     ce que la lecture libère de la place.
3. `HLS_MIN_FREE_MB=0` retire toujours la garde, celle-ci comprise.

### Écarté

- **Refuser (503) le barreau trop lourd.** Le spectateur veut voir son film, pas une erreur.
- **Déplacer l'espace de travail sur un disque plus grand.** Il se remplirait plus tard, et la
  session à 0,8× saccaderait autant.
- **Baisser le plafond de quinze minutes pour tous.** Il protège AVPlayer, et un débit courant y tient.

## Conséquences

- Un client déjà installé peut recevoir moins que ce qu'il a choisi. L'app ne l'affiche pas encore :
  son menu garde le barreau demandé.
- À l'étroit, une pause longue fige la playlist avant quinze minutes. AVPlayer peut alors abandonner,
  et l'app rouvre une session à la seconde atteinte (filet de l'ADR du 2026-12-08).
- Une session sans `purge` ne peut plus reculer aussi loin quand la place manque.
