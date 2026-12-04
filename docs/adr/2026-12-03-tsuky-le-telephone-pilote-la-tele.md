# Le téléphone pilote la télé

- **Statut :** proposé. Phases 1 (serveur), 2 (la télé publie et obéit),
  3 (un seul point de départ des lectures), 4 (le téléphone se connecte à
  une télé) et 5 (mini-lecteur et télécommande) faites et testées ; phase 6
  (essais réels) commencée sur Android et Android TV ; le reste suit
  `docs/telecommande-telephone.md`.
- **Date :** 2026-12-03
- **Portée :** le serveur (`server/remotecast/commands.go`, `state.go`,
  `server/handlers/remote_state.go`, `remote_control.go`, deux routes sous
  `/api/me/remote/`, la capacité `remote_state`) et côté app
  `models/remote_state.dart`, `models/remote_control.dart`,
  `services/api/remote_control.dart`, `services/remote_control_inbox.dart`,
  `remote_inbox_loop.dart`, `remote_state_publisher.dart` et, dans le
  lecteur, `hooks/use_remote_control.dart`, `hooks/remote_player_tracks.dart`,
  `player_screen_remote_link.dart`. Prolonge
  `2026-12-03-tsuky-envoyer-sur-un-appareil.md`.

## Contexte

Demande de l'utilisateur : depuis le téléphone, se connecter à une télé, puis
utiliser l'app comme d'habitude, mais que toute lecture parte sur la télé, et
tout piloter depuis le téléphone : avancer, reculer, pause, passer l'intro,
épisode suivant, pistes. « Envoyer sur un appareil » savait lancer un titre et
le mettre en pause, rien de plus, et la télécommande devinait l'état de la télé
d'après les signaux de lecture ordinaires, relus toutes les deux secondes.

Choix faits avec lui le 2026-12-03 : **toutes les télés où le compte du
téléphone est connecté**, même si elles affichent une autre personne ; **pas de
condition de Wi-Fi** ; un profil protégé par un code **s'ouvre sans le code**
quand l'envoi vient d'un téléphone connecté à ce compte.

Élargi le 2026-12-04 : **tout appareil du compte se pilote**, pas seulement
les télés, et la liste ne montre **que les appareils où Onyx est ouvert**
(décision 10).

## Décision

1. **L'appareil publie son état, la télécommande l'attend.** `PUT
   /api/me/remote/state` remplace l'état de la session qui l'envoie ;
   `GET /api/me/remote/devices/:id/state?since=V` attend la version suivante,
   20 s au plus, sur le modèle de la boîte d'ordres. L'état dit ce qui est lu,
   où, à quel rythme, si « Passer l'intro » est affiché, les épisodes voisins,
   les pistes et la question affichée. La position n'est publiée qu'au
   changement : la réponse porte `age_ms`, et la télécommande l'avance seule,
   sans dépendre de l'horloge des appareils.
2. **Toujours du long-polling, pas de WebSocket.** Le même mécanisme que la
   boîte d'ordres et la présence des invitations (ADR-0148) ; ni dépendance
   nouvelle, ni comportement incertain derrière les reverse proxies des
   installations auto-hébergées.
3. **L'état reste en mémoire, validé par le serveur** : `playback` dans une
   liste fermée, un titre obligatoire hors `idle`, positions et rythme bornés,
   64 pistes au plus dont une choisie, identifiants de piste courts
   (`[A-Za-z0-9._:-]{1,64}`), questions dans une liste fermée. Le paquet
   `remotecast` garde l'état tel quel, sans le lire.
4. **Les ordres s'étendent** : `seek_by` (relatif, ±600 s, pour que trois
   appuis fassent bien trente secondes), `skip_intro`, `next_episode`,
   `previous_episode`, `set_audio`, `set_subtitle` (vide coupe), `answer`
   (`still_watching`, `language_gap`, `next_up`, accepté ou non), et
   `from_start` pour `play`. `remotecast.Validate` tient la liste et efface ce
   qu'une action n'utilise pas.
5. **Une télé écoute pour chaque compte de son carnet.** Elle attend la boîte
   de la personne affichée et, avec `shown=0`, celle des autres comptes qu'elle
   garde sur ce serveur. La liste du téléphone la montre alors joignable avec
   `other_profile` ; ni ce qu'elle lit ni son état ne se disent, puisque c'est
   la lecture d'une autre personne. Un `play` y attend quand même : c'est lui
   qui fera passer la télé sur ce compte (phase 2 du plan).
   Le passage sur ce compte ne demande pas son code de profil : l'ordre vient
   d'un téléphone déjà connecté à ce compte (décision du 2026-12-03). Les
   autres ordres venus d'un compte non affiché sont ignorés.
6. **Une présence qui change réveille les télécommandes** sans changer de
   version : appareil parti, revenu, passé à une autre personne.
7. **La télé relève son état, elle ne l'écoute pas.** Toutes les 400 ms, le
   lecteur se décrit (titre, phase, position, pistes, question à l'écran) ;
   une requête ne part que si la description change, la position seule ne
   comptant qu'en cas de saut de plus de 1,5 s. Une question, une piste ou un
   épisode qui arrive passent par trop de chemins pour qu'un évènement par
   chemin n'en oublie aucun. Les ordres passent par les gestes de l'écran
   (mêmes méthodes que ses touches et ses boutons) : une séance « Regarder
   ensemble » suit comme si on avait appuyé sur la télé.
8. **Toute lecture part de `PlaybackLauncher`.** `play` est la lecture que
   la personne demande ; un crochet unique, `elsewhere`, posé par la
   télécommande du téléphone, la fera partir sur la télé. `playHere` est
   celle qui ne peut que rester sur l'appareil : lien partagé (pas de
   compte), séance « Regarder ensemble » qu'on rejoint, « Reprendre ici »,
   ordre reçu d'une télécommande. Les vidéos de l'appareil et les
   téléchargements passent par `play` : c'est le crochet qui saura les
   garder ici. Un test interdit de construire `PlayerScreen` ailleurs que
   dans le lanceur et le lecteur.
9. **Le téléphone tient une session avec une télé** (`RemoteSession`) :
   la télé choisie dans « Piloter une télé » est retenue par compte sur
   l'appareil, et retrouvée à l'ouverture de l'app si elle est allumée ;
   éteinte, rien ne se passe. Une télé sans réponse pendant 30 s est lâchée
   (les lectures reviennent sur le téléphone, avec un message) mais reste
   retenue ; une télé retirée du compte (404) est oubliée. Un envoi raté ne
   se rabat pas en silence sur le téléphone : le message propose « Lire
   ici ». Une vidéo de l'appareil se lit toujours sur lui.
10. **Tout appareil du compte se pilote, s'il a Onyx ouvert.** La liste
   « Piloter un appareil » (`remoteTargetsOf`) garde les appareils
   joignables, quelle que soit leur plateforme, plus celui qu'on pilote déjà
   pour pouvoir s'en défaire ; un appareil éteint ou fermé n'y figure pas.
   La plateforme annoncée ne sert plus qu'à l'icône : une télé se reconnaît
   à `Android TV`, `tvOS`, `webOS` (le téléviseur LG s'annonçait comme le
   web ; il dit maintenant `webOS` et son nom de télé, `ClientIdentity`).
   Une télé ne pilote rien : pas de ligne dans son menu. Le serveur listait
   déjà tous les autres appareils du compte ; rien n'y change. Les noms de
   fichiers et de classes (`RemoteTvPicker`, `TvRemoteScreen`…) restent ceux
   de la v1 des télés.
11. **Pas de découverte sur le réseau local.** Le téléphone et la télé ne se
   parlent qu'à travers le serveur, depuis n'importe quel réseau.
12. **Le mini-lecteur vit dans la coquille**, pas au-dessus du navigateur
   racine comme le plan le prévoyait : tout ce qui doit le couvrir (lecteur,
   télécommande, feuilles, dialogues) s'ouvre déjà sur la racine, et les
   fiches s'ouvrent dans la coquille, où il reste visible. La coquille
   réserve sa hauteur sous le contenu des pages.
13. **Deux télécommandes** : la complète (`TvRemoteScreen`) pour la télé
   pilotée, qui suit `RemoteSession` ; celle d'avant pour « Envoyer sur un
   appareil » vers un PC ou un téléphone, et pour un serveur sans
   `remote_state`. `openRemoteControl` choisit.
14. **La phase publiée suit la demande avant le moteur**
   (`RemotePlayerPhase.of`) : un lecteur en pause qui cherche reste « en
   pause », « en tampon » ne se dit que d'un lecteur qui veut lire. Le
   téléphone tire le sens de son bouton de cette phase ; dite « en tampon »
   pendant une recherche en pause, elle lui faisait envoyer « pause » à qui
   voulait relancer (essais réels du 2026-12-03).

### Écarté

- **WebSocket**, voir 2.
- **Publier l'état à chaque seconde** : quarante fois plus de requêtes pour une
  barre qui avance de toute façon à un rythme connu.
- **Ne piloter que les télés** (v1 du 2026-12-03) : un ordinateur ou un
  téléphone lit avec le même lecteur et obéit aux mêmes ordres ; les réserver
  à « Envoyer sur un appareil » privait d'une télécommande complète.
- **Montrer grisés les appareils fermés** : on ne peut rien en faire, et la
  liste s'allongeait de chaque appareil vu un jour.
- **Limiter la liste aux télés qui affichent ce compte** : une télé familiale
  sur le profil d'un autre aurait paru éteinte.

## Conséquences

- Une télé qui garde trois comptes tient trois attentes de 20 s.
- **Sécurité :** on ne commande et on ne lit que les sessions de son compte
  (`404` sinon) ; l'état d'une session n'est visible que si l'appareil affiche
  ce compte. Ouvrir un profil à code depuis le téléphone revient à taper le
  code : la personne qui tient ensuite la télécommande de la télé a ce profil
  ouvert.
- Un serveur sans `remote_state` garde la télécommande d'avant (relecture de
  l'appareil toutes les deux secondes, cinq ordres).
- L'app coupe un titre trop long et compte les pistes avant d'envoyer : un
  état hors bornes serait refusé en entier.
- Épinglé par `server/remotecast/commands_test.go`, `state_test.go`,
  `server/handlers/remote_state_test.go`, `app/test/api_contract_test.dart`,
  `app/test/remote_control_test.dart`, `app/test/remote_state_test.dart`,
  `app/test/playback_launcher_test.dart`,
  `app/test/playback_launcher_guard_test.dart`,
  `app/test/remote_session_test.dart`, `app/test/account_menu_test.dart`,
  `app/test/tv_remote_test.dart` ;
  le format par `contract/remote_state.json`.
