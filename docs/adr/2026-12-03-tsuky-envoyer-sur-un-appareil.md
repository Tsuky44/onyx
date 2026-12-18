# Envoyer un média sur un autre appareil du compte

- **Statut :** accepté. Couvert par les tests (serveur et app) ; **pas encore essayé entre deux
  appareils réels**.
- **Date :** 2026-12-03
- **Portée :** le serveur (`server/remotecast/`, `server/handlers/remote_control.go`,
  `remote_control_lookup.go`, quatre routes sous `/api/me/remote/`, la capacité `remote_control`),
  et côté app `services/remote_control_inbox.dart`, `services/api/remote_control.dart`,
  `models/remote_control.dart`, `screens/remote/remote_control_screen.dart`,
  `screens/player/hooks/use_remote_control.dart`, `widgets/global/send_to_device_sheet.dart`,
  `send_to_device_button.dart`, `remote_control_opener.dart`.

## Contexte

Demande de l'utilisateur : depuis le téléphone, toucher un bouton, voir les appareils compatibles où
Onyx est installé, en choisir un, et le média s'y lance.

Choix faits avec lui le 2026-12-03 : d'abord **l'appli ouverte sur la cible** (le réveil d'une appli
fermée viendra ensuite) ; **les appareils du même compte** seulement ; après l'envoi, **le téléphone
devient la télécommande**. Cibles visées : Android TV, LG webOS, Apple TV, Windows.

## Décision

1. **Un appareil est une session.** La liste part des sessions du compte (`listDevices`). Il est
   « joignable » tant que son app attend sa boîte d'ordres en long-polling
   (`GET /api/me/remote/inbox?since=N`, 20 s), comme la présence de l'ADR-0148. Une attente
   abandonnée par l'app (arrière-plan, fermeture) le retire aussitôt.
2. **Une boîte à part de celle des invitations.** La présence des invitations est par compte, un
   ordre vise un appareil précis, et les deux n'ont ni la même durée de vie ni les mêmes droits.
   Coût : une requête de plus toutes les vingt secondes par appareil ouvert.
3. **Les ordres vivent en mémoire trente secondes** : `play`, `pause`, `resume`, `seek`, `stop`.
   Les numéros partent de l'heure du serveur, pour qu'un redémarrage n'en redonne aucun.
4. **Un compte ne commande que ses appareils.** Un appareil d'un autre compte répond `404`, une app
   fermée `409`. Un média que le compte ne peut pas lire ne s'envoie pas. *Depuis le 2026-12-18, un
   parent commande aussi ceux de son enfant
   (`2026-12-18-fytroz-un-parent-pilote-les-appareils-de-son-enfant.md`).*
5. **L'état de la télécommande vient des signaux de lecture existants** (`POST /api/playing`) : la
   cible n'a rien de neuf à annoncer. Le téléphone relit `GET /api/me/remote/devices/:id` toutes les
   deux secondes tant que l'écran est vu.
6. **Sur la cible, un ordre fait le même geste qu'une touche** (`PlayerRemoteControl`) : une séance
   « Regarder ensemble » suit. Sans lecteur ouvert, seul `play` a un sens et en ouvre un. Devant le
   choix du serveur ou de la personne, la boîte n'attend pas.
7. **Pas de bouton d'envoi sur un téléviseur** : il reçoit.

### Écarté

- **Google Cast, AirPlay.** Ils changent ce qui lit (récepteur Cast, lecture AirPlay) au lieu
  d'ouvrir Onyx, et ne couvrent pas toutes les cibles.
- **Découverte sur le réseau local** (mDNS, SSDP). Il faudrait une pile par plateforme, et le
  serveur connaît déjà les appareils du compte, même hors du réseau de la maison.
- **Notifications push** pour réveiller l'appli : Onyx n'a pas ce service, et un téléviseur ne
  l'ouvre pas pour autant.

## Conséquences

- **Une appli fermée n'est pas réveillée.** Elle apparaît grisée, « Ouvrez Onyx sur cet appareil »
  (14 jours après sa dernière activité). Le réveil demande un moyen par plateforme, à étudier :
  Cast Connect pour Android TV, protocole local de LG pour webOS ; aucun moyen officiel connu sur
  Apple TV.
- Les sous-titres, la piste audio et le volume ne se règlent pas depuis la télécommande.
- Épinglé par `server/remotecast/remotecast_test.go`, `server/handlers/remote_control_test.go`,
  `app/test/remote_control_test.dart` ; le format par `contract/remote_devices.json` et
  `contract/remote_inbox.json`.
