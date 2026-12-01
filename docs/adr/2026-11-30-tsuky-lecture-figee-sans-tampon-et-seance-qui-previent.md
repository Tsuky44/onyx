# Une lecture figée sans tampon se rattrape, et la séance attend celle qui décroche

- **Statut :** accepté. Signalé par l'utilisateur après une séance « Regarder ensemble »
  (2026-11-29) : hôte sur Mac, invitée sur un Galaxy S21. Deux fois, le téléphone est resté
  sur une image fixe, sans son, et il a fallu relancer la séance. Côté Mac, rien ne l'a signalé.
  Couvert par des tests ; **pas encore revu en séance réelle**. Ce qui a figé ExoPlayer (le
  décodeur Dolby Vision Exynos ou la sortie audio E-AC3, après une réouverture et des recherches)
  **n'est pas établi** : aucune ligne du journal ne couvre les treize minutes du gel.
- **Date :** 2026-11-30
- **Portée :** `screens/player/playback/frozen_clock.dart` (nouveau),
  `playback/playback_rescue.dart`, `playback/stream_cut_recovery.dart`,
  `hooks/player_controller_rescue.dart`, `hooks/player_controller_cut.dart`,
  `hooks/use_player_watch_party.dart`, `services/watch_party.dart`, `l10n/en.dart`,
  `server/handlers/watch_party.go` (`expireWaits`), et leurs tests.
- **Prolonge** l'[ADR du 2026-11-24](2026-11-24-fytroz-lecture-figee-rattrapee-et-anneau-qui-s-efface.md)
  (échelle de rattrapage) et l'[ADR-0029](0029-regarder-ensemble.md) §4 bis (attente d'un
  appareil qui charge).

## Contexte

Le journal du téléphone montre une coupure réseau (DNS non résolu), une panne ExoPlayer, puis
la reprise après coupure à 2159 s. Ensuite, plus rien jusqu'à la sortie du lecteur, treize
minutes plus tard. Les statistiques ne comptent que 20 s de tampon sur la séance : le lecteur
n'était donc pas en chargement. Il se disait **en lecture**, mais sa position ne défilait plus.

Personne ne surveillait ce cas :

- `PlaybackRescue` ne jugeait qu'un moteur qui se dit en tampon après une recherche ;
- `StreamCutRecovery` se disait réussie dès que le moteur avait reçu le flux, pas quand l'image
  repartait ;
- la séance n'attend qu'un appareil qui annonce un chargement. Celui-ci se disait prêt : la
  séance le faisait sauter vers les autres toutes les deux secondes, sans trace au journal ;
- au bout de 20 s, le serveur cesse d'attendre un appareil qui charge, sans action : les autres
  repartaient sans savoir pourquoi ;
- un « je charge » perdu dans la coupure n'était jamais redit.

## Décision

1. **`FrozenClock`** : relevée chaque seconde par `PlaybackRescue`. Tant que la lecture doit
   défiler (demandée, annoncée en cours par le moteur, hors tampon, hors ouverture, à plus de
   5 s de la fin), six relevés sans que la position s'écarte de 300 ms de son ancrage font une
   lecture figée. Un bond annoncé par une recherche (`noteSeek`) déplace l'ancrage sans
   remettre le compte à zéro : les recalages de la séance ne passent plus pour une lecture.
2. **Une lecture figée monte l'échelle de rattrapage** existante : rouvrir, puis transcoder,
   puis l'écran d'échec. Le journal dit `Player: lecture figée à Ns sans tampon`, puis l'échelon.
   Une pause imposée par le système (appel, casque débranché) n'est pas une lecture : le moteur
   ne se dit pas en cours.
3. **La reprise après coupure se vérifie** : `flux rouvert à Ns après la coupure (N ms)` au
   journal, puis le rattrapage en juge comme après une recherche. Une tentative ratée se dit au
   journal au lieu d'être avalée.
4. **En séance, une lecture figée est un chargement** (`isLoading`, `isBusy`) : les autres
   l'attendent (« En attente de… ») et ne la recalent plus pendant qu'on la rouvre.
5. **Un état de chargement non transmis se renvoie**, deux secondes plus tard. Ce n'est pas
   redemander une attente que le serveur a levée (ADR-0029 §4 bis tient toujours) : le serveur
   n'en avait jamais rien su.
6. **Le serveur annonce l'appareil qu'il cesse d'attendre** : action `lagging`, affichée aux
   autres « X a du mal à suivre — la lecture reprend sans attendre ». Un ancien client l'ignore.
7. **Chaque recalage par recherche de la séance passe au journal** (écart et cible).

### Écarté

- **Envoyer la position réelle de chaque participant avec le long-poll** pour que le serveur
  repère un appareil qui ne suit pas : plus général, mais change le contrat et le serveur pour
  un cas que le point 4 couvre déjà. À reprendre si le journal montre des appareils lents sans
  être figés.
- **Ne plus remettre à zéro la mesure de la qualité Auto sur un recalage de séance** : une
  recherche vide bien le tampon, et l'ADR-0056 veut qu'elle passe par `_noteDisturbance()`.
- **Un garde dans le natif Android** (détection du blocage d'ExoPlayer) : propre à un moteur,
  alors que la règle vaut pour tous.

## Conséquences

- Une lecture qui se fige se rouvre au bout d'environ six secondes au lieu de jamais, puis passe
  au transcodage si la réouverture ne suffit pas.
- En séance, l'hôte attend l'appareil figé (jusqu'aux 20 s du serveur) puis est prévenu.
- Le journal d'un prochain gel dira quel échelon a rendu l'image, et donc s'il faut écarter le
  Direct Play Dolby Vision sur ces téléphones.
- Épinglé par `frozen_clock_test.dart`, `playback_rescue_test.dart` (groupe « une lecture qui se
  dit en cours mais ne défile plus »), `watch_party_session_test.dart` (« a loading report lost
  in a network cut is sent again », « the others are told when the party stops waiting ») et
  `TestWatchPartyTellsOthersWhoCouldNotKeepUp`.

## À vérifier

- En séance réelle, Mac + Android : couper le Wi-Fi du téléphone quelques secondes, et voir le
  journal dire la reprise, et l'hôte attendre puis être prévenu.
- Qu'un moteur lent à rapporter sa position (Apple TV, web) ne se dise pas figé en lecture saine.
