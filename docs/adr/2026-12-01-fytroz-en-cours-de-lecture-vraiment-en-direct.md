# « En cours de lecture » est vraiment en direct

- **Statut :** accepté. Demande de l'utilisateur du 2026-12-01 : la section du tableau de bord doit
  être en direct, le temps défile si la lecture joue et ne bouge pas si elle est en pause. Les tests Go
  passent ; le Dart est écrit sans Flutter sur la machine : **ni compilé, ni vu sur un appareil**.
- **Date :** 2026-12-01
- **Portée :** `server/handlers/activity.go`, `activity_live.go` (nouveau), `playback_handoff.go`,
  `ping.go` ; `app/lib/screens/player/hooks/playback_reporter.dart`, `announced_position.dart`
  (nouveau), `player_controller_{transport,startup,hls,cut}.dart`, `use_playback_handoff.dart` ;
  `app/lib/services/live_activity_watch.dart`, `app/lib/utils/live_playback_clock.dart` (nouveaux) ;
  `app/lib/screens/settings/pages/dashboard_page.dart` et les widgets qui en sortent.

## Contexte

Le tableau de bord relisait la liste toutes les 5 s et affichait la position du dernier signal, que le
lecteur n'envoyait que toutes les 15 s : le temps restait figé, puis sautait. Une pause, une reprise ou
un saut se voyait avec jusqu'à 20 s de retard. « EN DIRECT » restait affiché quoi qu'il arrive, et une
app tuée gardait sa carte une minute.

## Décision

1. **Le lecteur dit comment il avance.** Son signal porte la position à la milliseconde, son rythme
   (0 en pause ou quand le tampon se remplit, sinon la vitesse choisie) et le délai avant le prochain.
2. **Il le dit dès que ça change.** `PlaybackReporter.notice()` est appelé à chaque évènement du moteur
   et compare la lecture à ce que le dernier signal laissait prévoir. Une pause, un saut ou une vitesse
   se reconnaissent donc sur tous les moteurs, sans que chaque chemin qui déplace la lecture ait à le
   déclarer. Au plus un signal par 800 ms ; le premier part tout de suite, le dernier état part
   toujours. Un arrêt du tampon de moins de 600 ms ne se dit pas.
3. **Un signal à la fois.** Le suivant attend le retour du précédent (5 s au plus), et l'arrêt attend
   celui qui est en route : deux requêtes parties ensemble pouvaient arriver dans l'autre ordre.
4. **Le battement passe à 5 s en lecture**, et reste à 15 s en pause. C'est son absence qui arrête le
   temps d'une app tuée. L'envoi de la progression battait déjà à 5 s.
5. **Le serveur avance la position jusqu'à l'instant de sa réponse**, et l'app compte depuis la
   réception, sur une horloge monotone. Aucune heure n'est comparée d'une machine à l'autre.
6. **L'écran attend, il ne sonde pas.** `GET /api/admin/activity/live` tient la requête jusqu'à ce
   qu'une lecture change, 10 s au plus : la forme de `/api/progress/revision`. Un battement conforme à
   ce qui était attendu ne réveille personne, et rien n'existe en mémoire quand aucun tableau de bord
   n'est ouvert. Une réponse toutes les 10 s par écran ouvert remplace une relecture toutes les 5 s.
7. **Le silence se voit.** Passé son battement plus 7 s, un lecteur est muet : sa position s'arrête et
   la carte le dit. Passé l'attente annoncée plus 3 s, ou à la première erreur, l'écran affiche
   « CONNEXION PERDUE » et tout se fige. La minute avant de quitter la liste ne change pas.
8. **Le temps affiché ne recule que pour un vrai saut arrière**, que le serveur numérote (`jump`) : la
   position d'un signal ne baisse d'elle-même dans aucun autre cas. Un recalage sur une position plus
   basse fait patienter l'affichage jusqu'à ce que la lecture l'ait rejoint. En pause, l'écart gardé est
   de 3 s au plus : au-delà, ce qu'on montrait venait d'un appareil resté muet.
9. **« En pause » est la demande, pas le rapport du moteur.** AetherEngine et ExoPlayer se disent à
   l'arrêt pendant qu'ils chargent ou cherchent : envoyé tel quel, chaque saut aurait affiché une pause
   et retiré du temps regardé.
10. **Une seconde, une ligne.** Une minuterie à usage unique par carte, réveillée au changement de
    seconde, ne redessine que l'icône, la barre et le temps. Aucune en pause, hors de la vue ou sans
    lien. La barre ne s'anime que pour un saut : d'une seconde à l'autre elle bouge de moins d'un point.
    Le voyant ne bat que si une lecture avance. Le lecteur d'écran entend l'état et les minutes.

11. **Pendant un changement de source, c'est l'endroit où l'on va qui s'annonce** (`AnnouncedPosition`) :
    l'ancienne session HLS parle encore sans son décalage, mpv annonce 0:00, et AetherEngine rend la main
    avant d'avoir chargé. La position tient jusqu'à ce que le moteur y soit, 30 s au plus ; une recherche
    entre-temps la déplace. Vaut aussi pour la progression envoyée au même moment.
12. **Un signal perdu se redit** 0,8 s puis 5 s plus tard. Au troisième échec de suite, le serveur est
    tenu pour injoignable et il ne reste que le battement de 15 s, celui d'avant : hors ligne, chaque
    essai est une ligne d'erreur au journal.
13. **Chaque lecteur porte un nom** (`play_id`). Un appareil qui enchaîne en a deux un instant : le
    serveur ignore pendant une minute les signaux de celui qui vient d'être remplacé, restés en route.
    Au-delà, qu'il parle encore veut dire qu'il lit vraiment (deux onglets), et il reprend la place.
14. **« Reprendre ici » se sait en attente** (`announcing`) : le sondage des relais n'interroge pas le
    serveur tant que le « start » ne lui est pas arrivé, et ignore une réponse demandée avant.
15. **L'envoi du journal ne retient pas le signal d'arrêt plus de 10 s.** Sans borne, une TV qui se
    réveille restait jusqu'à 45 s sans signal, et le titre en lecture redevenait supprimable.

### Ce que cela garde

- **Le temps regardé** ne dépend plus du nombre de signaux : le reste de l'arrondi passe au suivant.
  Arrondi à chaque écart, comme avant, des signaux à 400 ms n'en auraient compté aucun. Le plafond de
  45 s, la reprise d'une ligne dans les 5 minutes et les 30 s minimales ne changent pas. Une image qui
  n'avance pas (chargement, tampon vide) n'est pas regardée. C'était déjà le cas sous ExoPlayer et
  AetherEngine, qui s'y disent à l'arrêt ; **c'est nouveau sous mpv**, qui s'y dit en lecture et dont les
  remises en tampon comptaient.
- **La base n'écrit pas plus** : la ligne d'historique se réécrit toutes les 14 s au plus tôt, ou à un
  changement, quel que soit le battement.
- **La reprise sur un autre appareil** (`livePlayback`) suit le rythme annoncé : juste à 2×, et sans le
  temps d'un tampon vide. Sans rythme annoncé, elle est calculée comme avant.

### Corrigé au passage

- L'arrêt de l'épisode quitté part après l'envoi de son journal et arrivait souvent derrière le début
  du suivant. Le serveur y lisait l'arrêt de la lecture en cours : l'épisode suivant disparaissait du
  tableau de bord jusqu'au prochain battement, et sa ligne d'historique naissante était effacée. Un
  arrêt ne ferme plus que la lecture de son propre média.

### Compatibilité

- **App récente, serveur plus ancien** (sans `activity_live`) : la liste se relit toutes les 5 s et rien
  ne défile, comme avant.
- **App plus ancienne, serveur récent** : elle n'annonce pas son rythme. Sa position s'affiche à chaque
  battement et ne défile pas entre deux : le faire aurait montré 15 s de temps inventé derrière chaque
  pause qu'elle n'a pas encore dite.

## Écarté

- **Relire plus vite** (toutes les secondes) : `GET /api/admin/server` compte la bibliothèque entière,
  et une pause serait quand même restée cachée derrière les 15 s du lecteur.
- **Un WebSocket ou un flux d'évènements** : un second mécanisme à tenir sur neuf plateformes et à
  travers les proxys, quand l'attente longue sert déjà la progression et « Regarder ensemble ».
- **Déclarer chaque saut** là où il se fait : plusieurs chemins déplacent la lecture, et le
  prochain l’aurait oublié.
- **Envoyer l'heure du lecteur** : deux appareils n'ont jamais la même.

## Conséquences

- Délais, hors réseau : début, arrêt, pause, reprise, saut et épisode suivant partent aussitôt (800 ms
  si un autre signal vient de partir), et l'écran les reçoit dans les 250 ms. App tuée : le temps
  s'arrête 12 s après son dernier signal. Serveur arrêté : tout de suite ; réseau perdu en silence :
  13 s au plus.
- Les chiffres du haut (mémoire, transcodages, base) se relisent toutes les 15 s au lieu de 5, et
  aussitôt qu'une lecture commence, s'arrête ou change de méthode.
- La notification « Reprendre » de l'accueil (`RemotePlaybackNotice`) montre les minutes restantes et
  se relit d'elle-même : elle n'a pas ce défaut et n'a pas changé.
- À vérifier sur un appareil : le défilement vu à côté du lecteur, les quatre moteurs, une session HLS
  reconstruite par un saut, et le Wi-Fi coupé d'un côté puis de l'autre.
