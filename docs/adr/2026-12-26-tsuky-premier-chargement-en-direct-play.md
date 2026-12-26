# ADR — Direct Play : un premier chargement qui ne se paie qu'une fois

- **Statut :** accepté, gains non mesurés sur appareil
- **Date :** 2026-12-26
- **Portée :** `packages/onyx_player_android` (`SubtitleReload.kt`, `PlayerHost.kt`),
  `app/lib/screens/player/` (sessions ExoPlayer, Tizen, webOS et mpv, contrôleur, démarrage),
  `server/streamcache/warm.go`, `server/handlers/playback_tickets.go`. Complète les ADR du
  2026-12-18 (démarrage Android, reprise sur image clé, OkHttp) et l'ADR-0036 (relais local).

## Contexte

Relecture du chemin entre l'appui sur Lecture et la première image, moteur par moteur :

1. **Android ouvrait le film au moins deux fois.** L'app envoie « pas de sous-titres » après chaque
   ouverture, puis à l'arrivée des pistes. Le natif rouvrait le média à chaque fois, même sans
   sous-titre externe à retirer, et annulait la reprise sur image clé.
2. **Tizen remplissait son tampon au début du film**, puis cherchait le point de reprise.
3. **Un disque en veille ou un NAS** ne se réveillait qu'à la première plage demandée par le moteur.
4. **Le relais local de mpv** ne démarrait qu'au premier flux HTTPS.
5. **Des échecs restaient muets** : ouverture ExoPlayer non attendue, repli HLS refusé pris pour une
   réussite, délai de 25 s armé seulement après `play`, drapeaux laissés levés par un retour au
   Direct Play raté.

## Décision

1. **Retirer un sous-titre externe absent ne rouvre rien** (`subtitleChangeReopens`). En poser un
   rallume le type texte, que « pas de sous-titres » coupe.
2. **ExoPlayer part avec 0,5 s d'avance et en exige 2 après une coupure** (1 s dans les deux cas
   avant). La seconde valeur est celle de media3 par défaut.
3. **AVPlay reçoit le point de reprise avant `prepareAsync`.** Les documentations de Samsung se
   contredisent sur ce point : un refus, ou une première position à plus de 15 s du point, ramène à
   la recherche d'avant. Sa première image ne s'annonce que lecture lancée.
4. **Le ticket de lecture réveille le disque** : le serveur lit en arrière-plan 2 Mo à chaque bout
   du fichier. Quatre lectures au plus en même temps, une par fichier et par minute, rien pour un
   téléchargement. Aucun ticket n'est ouvert d'avance, ce que l'ADR du 2026-11-23 a écarté.
5. **Le relais de mpv démarre pendant le ticket** (`warmConnection`).
6. **Un échec se dit.** Les commandes ExoPlayer attendent leur réponse, un repli refusé montre
   l'écran d'échec, le délai de 25 s court dès l'ouverture de l'écran, et webOS n'attend plus la
   promesse de `play`. Un retour au Direct Play raté passe au rattrapage (`PlaybackRescue`).
7. **Le retour au Direct Play n'attend plus la fermeture de la session HLS**, faite après
   l'ouverture du fichier.

### Écarté

- **Répondre à `/progress` sans attendre Emby.** L'app partirait d'une position périmée et la
  renverrait à Emby : le défaut que cette attente corrige.
- **Lire aussi la zone du point de reprise.** Sa place dans le fichier demande de lire l'index.

## Conséquences

- La ligne `PLAYER STARTUP`, avant et après sur le même film, donne le gain réel.
- Chaque lancement lit jusqu'à 4 Mo de plus sur le disque du serveur ; le moteur les relit depuis la
  mémoire.
- Une ligne très lente peut attendre un peu plus longtemps après une coupure, mais en a moins.

## À vérifier sur un appareil

1. Android TV : une seule ouverture au lancement, sous-titre externe visible après « Désactivés ».
2. Samsung : reprise au bon endroit, avec ou sans la ligne « reprise ignorée » au journal.
3. LG : lecture, pause et reprise inchangées.
