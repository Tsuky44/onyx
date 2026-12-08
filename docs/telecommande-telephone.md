# Le téléphone pilote la télé — plan d'implémentation

> Rédigé le 2026-12-03 sur `tsuky`. Statut : **proposé**, rien n'est codé.

## 1. Ce qu'on veut

Sur le téléphone, **Menu du compte → « Piloter une télé »** ouvre une fenêtre qui
liste les télés où Onyx est ouvert. On en choisit une : le téléphone est
**connecté**. À partir de là :

- l'app s'utilise **comme d'habitude** (accueil, fiches, recherche, calendrier,
  téléchargements…), mais **toute lecture part sur la télé** au lieu de s'ouvrir
  sur le téléphone ;
- un **mini-lecteur** reste en bas de l'écran sur toutes les pages : affiche,
  titre, lecture/pause, fine barre de progression. Un appui ouvre la
  **télécommande plein écran**, un glissement vers le bas la referme. On n'y est
  jamais bloqué ;
- la télécommande fait **tout ce que fait le lecteur de la télé** : lecture/pause,
  barre de temps, ±10 s, passer l'intro, épisode suivant/précédent, pistes audio
  et sous-titres, « Vous regardez encore ? », compte à rebours de l'épisode
  suivant, arrêt, et « Reprendre sur ce téléphone ».

## 2. Ce qui existe déjà

Le socle « Envoyer sur un appareil » est commité sur `tsuky` (`e2448961`), avec
son ADR `docs/adr/2026-12-03-tsuky-envoyer-sur-un-appareil.md` :

| Couche | Fichier | Ce qu'il fait |
|---|---|---|
| Serveur, boîte | `server/remotecast/remotecast.go` | Une boîte d'ordres par session, en mémoire, réveillée par long-polling. Joignable = l'appareil attend sa boîte. Actions : `play`, `pause`, `resume`, `seek`, `stop`. |
| Serveur, routes | `server/handlers/remote_control.go`, `remote_control_lookup.go` | `GET /api/me/remote/devices`, `GET …/devices/:id`, `POST …/devices/:id/commands`, `GET /api/me/remote/inbox?since=N`. Tout reste dans le compte. |
| App, réception | `app/lib/services/remote_control_inbox.dart` | Boucle de long-polling, exécute les ordres sur le lecteur ouvert ou en ouvre un. |
| App, lecteur | `app/lib/screens/player/hooks/use_remote_control.dart` | Le lecteur s'inscrit et applique pause/lecture/recherche/arrêt/changement de média. |
| App, émission | `widgets/global/send_to_device_button.dart`, `send_to_device_sheet.dart` | Bouton sur les fiches film/série et dans le lecteur. |
| App, télécommande | `screens/remote/remote_control_screen.dart` | Écran : pause, ±10 s, barre de temps, arrêt. Relit l'état toutes les secondes. |
| Contrat | `contract/remote_devices.json`, `remote_inbox.json`, `remote_posters.json` | |

On **garde** ce socle et on l'étend. Ce qui manque pour la demande :

1. une **connexion durable** (aujourd'hui on envoie un titre, puis c'est fini) ;
2. le **routage de toutes les lectures** de l'app vers la télé : aujourd'hui
   `PlayerScreen(` est construit à ~14 endroits (accueil, fiche film, épisodes,
   recherche, calendrier, téléchargements, notifications…) ;
3. un **retour d'état riche** de la télé (intro visible, épisode suivant, pistes,
   dialogues) : la télé ne remonte aujourd'hui que position/durée/pause via le
   suivi de lecture ;
4. les **ordres** correspondants (passer l'intro, épisode suivant, pistes…) ;
5. le **mini-lecteur** global et l'**entrée dans le menu du compte**.

## 3. Choix d'architecture

### 3.1 Transport : on garde le long-polling

Les ordres passent déjà par `remotecast` en long-polling : le `POST` du téléphone
réveille l'attente de la télé immédiatement, la latence est celle d'un
aller-retour. On ajoute **le chemin inverse** sur le même modèle :

- la télé **publie son état** quand il change (`PUT /api/me/remote/state`,
  regroupé sur ~150 ms) ;
- le téléphone **attend l'état** suivant (`GET /api/me/remote/devices/:id/state?since=V`),
  réveillé à chaque publication, 20 s au plus comme la boîte.

La position n'est pas publiée à chaque seconde : l'état porte `position_ms` +
`rate` + l'heure de mesure, et le téléphone avance la barre lui-même (comme
`LivePosition` dans `activity_live.go`). On ne republie que sur un vrai
changement (pause, recherche, média, pistes, intro, dialogue).

**Écarté : WebSocket.** Nouvelle dépendance serveur, comportement des reverse
proxies chez les auto-hébergeurs, et deux mécanismes de présence au lieu d'un
(la présence des invitations, ADR-0148, est déjà en long-polling).

### 3.2 Un seul point de départ des lectures : `PlaybackLauncher`

Nouveau `app/lib/navigation/playback_launcher.dart` :

```dart
PlaybackLauncher.play(context, media,
    {Duration? position, bool fromStart = false, int? seasonNumber, ...});
```

- **Non connecté** → pousse `PlayerScreen` exactement comme aujourd'hui.
- **Connecté** et média envoyable → ordre `play` à la télé, retour haptique,
  mini-lecteur affiché (ou « Lancement sur Salon… » tant que la télé n'a pas
  annoncé le titre).
- **Connecté mais média non envoyable** → lecture locale avec un message court :
  vidéos de l'appareil (`isDeviceVideoId`), lien de partage (pas de compte),
  serveur hors ligne avec copie téléchargée.

Les ~14 appels directs à `PlayerScreen(` passent par lui. Un test d'architecture
interdit ensuite `PlayerScreen(` hors du lanceur et du lecteur lui-même (même
principe que le garde des 800 lignes).

### 3.3 Côté téléphone : `RemoteSession`

Nouveau `app/lib/services/remote_session.dart` (`ChangeNotifier`, fourni à toute
l'app) :

- `device` connecté (ou nul), `state` courant de la télé, `connect()`,
  `disconnect()`, `send(RemoteCommand)` ;
- boucle d'attente de l'état tant que l'app est visible, coupée en arrière-plan
  (même cycle de vie que `RemoteControlInbox`) ;
- **mise à jour optimiste** : appuyer sur pause change l'icône tout de suite,
  l'état de la télé confirme ou corrige (la fenêtre `_settle` de l'écran actuel
  passe ici) ;
- la télé ne répond plus (409 « plus ouvert ») pendant 30 s → déconnexion
  propre, message, lecture locale de nouveau ;
- dernière télé **mémorisée par serveur + compte** ; à la réouverture de l'app,
  reconnexion automatique **si elle est joignable**, sinon rien.

### 3.4 Côté télé : publier l'état, exécuter plus d'ordres

- Nouveau hook lecteur `use_remote_state_publisher.dart` : assemble l'état
  depuis le lecteur et `EpisodeNavigationController` et le publie sur
  changement. Hors lecteur, la télé publie `idle`.
- `PlayerRemoteControl` gagne les nouvelles actions, branchées sur **les mêmes
  fonctions que les touches** (`_skipIntroFromControl`, `_goToNextEpisode`,
  sélection de pistes…) : une séance « Regarder ensemble » suit donc sans code
  en plus.
- Sur la télé, petit avis discret au premier ordre d'un nouvel appareil :
  « Piloté depuis Pixel de Tsuky » (le champ `From` existe déjà).
- Vaut pour Android TV, webOS, Windows et Apple TV : sur Apple TV le lecteur
  natif reste piloté par Flutter (ADR-0120), donc le même hook s'applique.
  **La vérification Apple TV est pour fytroz** (pas de release Apple côté tsuky).

### 3.5 Quelles télés : toutes celles où mon compte est connecté

*Décidé par Tsuky le 2026-12-03.* La fenêtre liste **toutes les télés où le
compte du téléphone est connecté**, où qu'elles soient. Rien ne passe par le
Wi-Fi : le téléphone et la télé ne se parlent qu'à travers le serveur Onyx, donc
ça marche aussi en 4G ou depuis une autre maison. Pas de découverte locale
(mDNS/SSDP), comme le disait déjà l'ADR du socle.

« Connecté » veut dire : la télé garde une session de ce compte dans son carnet
(ADR-0078), **même si elle affiche en ce moment une autre personne**. Le socle ne
couvre pas encore ce cas : une télé n'attend ses ordres que pour la personne
affichée, si bien qu'une télé familiale sur le profil d'un autre apparaît grisée
(« Ouvrez Onyx sur cet appareil ») alors qu'elle est allumée.

Ce qu'il faut ajouter :

- **La télé écoute pour chaque compte de son carnet sur le serveur actif**, pas
  seulement pour la personne affichée : `RemoteControlInbox` tient une attente
  par compte (deux à quatre en pratique, une requête de 20 s chacune), chacune
  avec le jeton de ce compte. Le serveur n'a rien à changer : chaque session
  est déjà sa propre boîte.
- **Un ordre `play` pour un compte qui n'est pas affiché fait passer la télé sur
  ce compte** (la bascule ordinaire d'ADR-0078, qui vide ce que la personne
  précédente avait chargé), puis ouvre le lecteur. Les autres ordres (pause,
  recherche…) ne visent que le lecteur ouvert par ce compte et sont ignorés
  sinon : on ne met pas en pause le film de quelqu'un d'autre.
- **Code du profil** (ADR 2026-12-02-tsuky-mon-compte-et-son-profil) : l'ordre
  vient d'un appareil déjà connecté à ce compte, ce qui vaut déverrouillage. La
  télé bascule sans demander le code. *Décidé par Tsuky le 2026-12-03.* À dire
  dans l'ADR : qui tient la télé ensuite a ce profil ouvert, comme après une
  saisie du code.
- Dans la fenêtre du téléphone, une télé sur un autre profil s'affiche
  **joignable**, avec « Utilisée par quelqu'un d'autre » et sans dire ce qu'elle
  lit (ce n'est pas la lecture de ce compte).
- Une télé où le compte s'est déconnecté (session révoquée, retirée du carnet)
  disparaît de la liste : c'est déjà le cas (`revokeDevice` oublie la boîte).

## 4. Contrat

### 4.1 Ordres (étend `remotecast` + `SendRemoteCommand`)

| Action | Champs | Effet sur la télé |
|---|---|---|
| `play` | `media_id`, `position_seconds`, **`from_start`** (nouveau) | Ouvre/remplace le média. `from_start` distingue « Reprendre » de « Depuis le début ». |
| `pause` / `resume` / `stop` | — | Existant. |
| `seek` | `position_seconds` | Existant, absolu (barre de temps). |
| **`seek_by`** | `delta_seconds` (±600 max) | ±10 s : relatif, pour que trois appuis rapides fassent bien 30 s. |
| **`skip_intro`** | — | Comme le bouton « Passer l'intro ». Sans effet s'il n'est pas affiché. |
| **`next_episode`** / **`previous_episode`** | — | Comme dans le lecteur, y compris l'attente de langue. |
| **`set_audio`** | `track` | Piste audio par identifiant donné dans l'état. |
| **`set_subtitle`** | `track` (vide = désactivés) | Idem. |
| **`answer`** | `prompt`, `choice` | Répond au dialogue affiché : « Vous regardez encore ? », « Continuer en japonais », compte à rebours de l'épisode suivant (lancer / annuler). |

Le serveur valide la liste des actions, borne les champs, garde le média de
`play` lisible par le compte (déjà fait), et ne transmet `track`/`prompt` que
sous forme de jetons courts (pas de texte libre).

### 4.2 État publié par la télé

```json
{
  "version": 42,
  "status": "playing | paused | buffering | idle | starting",
  "media": { "id": 1, "title": "…", "show_title": "…", "season": 1, "episode": 3,
             "poster_url": "…", "backdrop_url": "…" },
  "position_ms": 123000, "duration_ms": 2580000, "rate": 1.0, "measured_at": "…",
  "skip_intro": true,
  "next_episode": { "id": 2, "title": "…" },
  "previous_episode": { "id": 0, "title": "…" },
  "audio": [{ "id": "a1", "label": "Français 5.1", "selected": true }],
  "subtitles": [{ "id": "s2", "label": "Anglais", "selected": false }],
  "prompt": { "kind": "still_watching | language_gap | next_up", "seconds_left": 8 }
}
```

`remotecast` garde le dernier état par session (en mémoire, comme la boîte),
avec un numéro de version et un canal réveillé à chaque publication. Fichiers de
contrat : `contract/remote_state.json`, mise à jour de `remote_inbox.json` ;
`api_contract_test.dart` les relit. Une capacité `remote_state` dans
`server_capabilities` permet à un téléphone récent face à un serveur ancien de
retomber sur l'écran actuel (relecture de l'appareil toutes les secondes).

## 5. Interface

### 5.1 Entrée : menu du compte

Dans `account_menu_panel.dart`, nouvelle ligne **« Piloter une télé »** (icône
télé), sous « Rejoindre une séance ». Connecté, elle devient **« Connecté à
Salon »**, qui rouvre la même fenêtre.

> « Connecter un appareil » existe déjà (appairage d'une télé par QR, ADR-0003) :
> d'où un autre verbe, pour ne pas confondre les deux lignes.

Pas de ligne sur une télé (une télé ne pilote pas une télé).

### 5.2 La fenêtre « Piloter une télé »

Cadre de dialogue Onyx partagé (ADR-0128) :

- **toutes les télés où le compte est connecté** (voir 3.5), sans condition de
  Wi-Fi ;
- les télés **joignables** en tête, avec ce qu'elles lisent (« Salon · Dune,
  1:12:40 »), ou « Utilisée par quelqu'un d'autre » si elle est sur un autre
  profil ; les télés vues récemment mais fermées, grisées, avec « Ouvrez
  Onyx sur cette télé » ;
- filtre sur la plateforme annoncée (Android TV, webOS, tvOS). Les PC et autres
  téléphones restent accessibles par l'actuel « Envoyer sur un appareil » ;

*Changé le 2026-12-04, à la demande de Tsuky* : la fenêtre devient
**« Piloter un appareil »** et propose **tout appareil du compte**, télé,
ordinateur ou téléphone, chacun avec l'icône de sa plateforme. Elle ne montre
**que ceux où Onyx est ouvert** : un appareil éteint ou fermé n'y figure plus
(plus de ligne grisée « Ouvrez Onyx sur cette télé »). Seul l'appareil piloté
reste, même muet, avec « Ne répond pas pour l'instant », pour pouvoir
« Arrêter de piloter ». L'avis ADR-0127 propose « Piloter » quel que soit
l'autre appareil. Une télé, elle, ne pilote toujours rien.
- connecté : la télé active cochée + **« Se déconnecter »** ;
- vide : explication courte + rafraîchissement automatique tant que la fenêtre
  est ouverte (une télé qu'on allume apparaît sans rien toucher).

### 5.3 Indicateur permanent

Connecté, une **icône télé pleine** apparaît dans la barre du haut du téléphone
(`mobile_top_bar.dart`) et du bureau (`shell_desktop_header.dart`). Un appui
ouvre la fenêtre de la 5.2.

### 5.4 Mini-lecteur

Nouveau `widgets/global/remote_mini_player.dart`, posé **au-dessus du
Navigator** (dans le `builder` de `MaterialApp`, `main.dart`) pour rester visible
sur les pages poussées (fiches, recherche) et pas seulement dans la coquille.

- affiche, titre / épisode, lecture/pause, ligne de progression qui avance seule ;
- au-dessus de la barre d'onglets, il **réserve sa hauteur** (padding de la
  coquille) pour ne rien masquer ;
- caché sur la télécommande plein écran, dans un lecteur local, et quand la télé
  ne lit rien (alors une puce « Connecté à Salon » plus discrète) ;
- appui → télécommande ; glissement vers le haut aussi.

Sur le téléphone, l'avis « Lecture sur un autre appareil — Reprendre ici »
(`remote_playback_banner.dart`, ADR-0127) **cède la place au mini-lecteur** quand
cette télé est celle qu'on pilote. Non connecté, cet avis gagne un second bouton
**« Piloter »**.

### 5.5 Télécommande plein écran

On fait évoluer `remote_control_screen.dart` (route modale, fermeture par
glissement vers le bas ou retour, la lecture continue) :

- fond flouté de l'image du titre, affiche, titre et épisode ;
- barre de temps avec aperçus d'images (ADR-0016) et heure de fin (ADR-0163) ;
- rangée centrale : −10 s, **lecture/pause**, +10 s ;
- **« Passer l'intro »** apparaît quand la télé l'affiche ;
- épisode précédent / suivant ;
- bouton **Audio et sous-titres** → feuille avec les pistes de la télé ;
- dialogues de la télé reflétés en carte : « Vous regardez encore ? » (Oui),
  « Épisode suivant dans 8 s » (Lancer / Annuler), « Continuer en japonais » ;
- **« Voir la fiche »** → ouvre la fiche ; ce qu'on y lance part sur la télé ;
- **« Reprendre sur ce téléphone »** → arrête la télé et ouvre le lecteur local à
  la même seconde (la passation `playback_handoff.go` existe) ;
- **Arrêter**.

Retour haptique léger à chaque ordre. Les gestes de la télécommande ne passent
jamais par le lecteur local.

*Changé le 2026-12-04, à la demande de Tsuky* (maquette validée, voir
`docs/adr/2026-12-04-tsuky-reglages-du-lecteur-depuis-le-telephone.md`) :
l'appareil piloté est une pastille en haut, qui ouvre « Piloter un appareil » ;
l'image du titre passe en 16:9, « Passer l'intro » posé dessus ; sous les
commandes, deux onglets, **« À suivre »** (séries : épisodes voisins, tous les
épisodes) et **« Paramètres »** : la **qualité** dépliée en tête, puis audio,
sous-titres, vitesse, format d'image et minuterie de veille, tout ce que le menu
à roue crantée de la télé propose. « Voir la fiche » et « Arrêter » passent dans
le menu ⋯ ; « Reprendre sur ce téléphone » reste en bas.

### 5.6 Boutons de lecture

Connecté, les boutons « Lire / Reprendre » des fiches portent une petite icône
télé et un libellé **« Lire sur Salon »**, pour qu'on sache où la lecture part.

### 5.7 i18n

Chaque chaîne en FR (clé `tr()`) et EN (`app/lib/l10n/en.dart`), formulations
neutres. Messages d'erreur serveur nouveaux : `server/i18n/en.go`.

## 6. Phases

Chaque phase se termine par `go vet`/`go test` (Docker golang:1.27), `flutter
test`, `dart format` sur les seuls fichiers touchés, `graphify update .`.

**Phase 0 — Mettre le socle au propre.** *Faite le 2026-12-03* : socle relu,
tests serveur et app verts, commité seul (`e2448961`). Reste à l'essayer entre
deux appareils réels.

**Phase 1 — Serveur.** *Faite le 2026-12-03 (`9e67877c`)* ; la clé d'état
s'appelle `playback` (et non `status`) et la réponse à une question est un
booléen `accept`, voir l'ADR. Nouvelles actions et validation dans `remotecast` et
`SendRemoteCommand` ; état publié par session (version, réveil, expiration) ;
routes `PUT /api/me/remote/state` et `GET …/devices/:id/state` ; capacité
`remote_state` ; contrats. Tests : réveil de l'attente d'état, version
monotone, état d'un autre compte invisible, bornes des champs, actions
inconnues refusées.

**Phase 2 — La télé publie et obéit.** *Faite le 2026-12-03 (`8eed1928`)* :
`RemoteStatePublisher` relève l'état toutes les 400 ms et ne publie qu'au
changement ; `RemoteInboxLoop` par compte du carnet ; le lecteur se décrit et
répond dans `player_screen_remote_link.dart`, pistes par
`remote_player_tracks.dart` ; l'état sérialisé reste dans les bornes du
serveur. Prévu : `use_remote_state_publisher`,
`PlayerRemoteControl` étendu, `RemoteControlInbox.apply` pour les nouvelles
actions, état `idle` hors lecteur, avis « Piloté depuis ». La télé écoute pour
chaque compte de son carnet et bascule sur le bon compte avant un `play`
(voir 3.5). Tests unitaires de l'assemblage de l'état, de chaque ordre, de la
bascule de compte, et d'une pause venue d'un autre compte que celui qui lit
(ignorée).

**Phase 3 — `PlaybackLauncher`.** *Faite le 2026-12-03 (`fc3b8254`)* :
`app/lib/navigation/playback_launcher.dart`. Sept départs passent par `play`
(accueil, fiche film, épisode, calendrier, recherche, téléchargements, vidéos
de l'appareil), quatre par `playHere` (lien partagé, « Regarder ensemble »,
« Reprendre ici », ordre reçu) ; le lecteur garde ses trois remplacements.
Le crochet `PlaybackLauncher.elsewhere` attend la phase 4 ; le garde est
`test/playback_launcher_guard_test.dart`. Prévu : remplacer les ~14 constructions de
`PlayerScreen` ; test d'architecture qui les interdit ailleurs. À ce stade,
non connecté, **rien ne change** pour personne : c'est une phase de
plomberie, vérifiable seule.

**Phase 4 — `RemoteSession` + entrée + fenêtre.** *Faite le 2026-12-03* :
`services/remote_session.dart` (suivi de l'état, position avancée au rythme
annoncé, pause et recherche montrées avant confirmation, télé lâchée après
30 s sans réponse, oubliée si elle quitte le compte, relue toutes les 3 s
quand elle n'a pas de boîte, retenue par compte et retrouvée à l'ouverture si
elle est allumée) ; `widgets/global/remote_tv_picker.dart`,
`remote_tv_button.dart`, `remote_tv_playback.dart` (le crochet
`PlaybackLauncher.elsewhere`). En attendant le mini-lecteur de la phase 5, un
lancement sur la télé se dit par un message avec « Télécommande », qui ouvre
la télécommande d'avant ; un envoi raté propose « Lire ici ». Libellés
retenus : « Piloter une télé » et, connecté, « Télé pilotée : Salon » (la
forme neutre plutôt que « Connecté à »). Un téléviseur LG s'annonce
désormais `webOS` et sous son nom de télé, plutôt que `Web` et
« Navigateur » : sans cela la fenêtre ne pouvait pas le reconnaître.
Prévu : service, ligne du menu,
fenêtre de choix, indicateur dans les barres du haut, mémoire de la dernière
télé. Le lanceur route vers la télé.

**Phase 5 — Mini-lecteur et télécommande.** *Faite le 2026-12-03* :
`widgets/global/remote_mini_player.dart`, posé dans la coquille plutôt qu'au
-dessus du navigateur racine (le lecteur, la télécommande, les feuilles et les
dialogues, tous sur la racine, le recouvrent d'eux-mêmes ; il reste visible sur
les fiches, ouvertes dans le navigateur de la coquille). Au-dessus de la barre
d'onglets sur téléphone, dans le coin en bas à droite ailleurs ; la coquille
réserve sa hauteur, il s'efface sous le clavier et pendant la recherche. Pas de
puce « Connecté à Salon » quand la télé ne lit rien : l'icône télé de la barre
du haut le dit déjà. Télécommande complète : `screens/remote/tv_remote_screen.dart`
(et `tv_remote_panels.dart` : questions de la télé, feuille des pistes), sur
`RemoteSession`, ouverte par `openRemoteControl` quand l'appareil est la télé
pilotée ; l'écran d'avant reste celui d'« Envoyer sur un appareil ». Pas
d'aperçus d'images dans la barre de temps : la télé ne publie pas de quoi les
trouver. « Reprendre ici » arrête la télé puis ouvre le lecteur à la même
seconde, avec le titre complet que le serveur connaît des lectures du compte.
Bouton de la fiche : « Lecture · Salon » avec l'icône télé (la clé
`{0} sur {1}` veut déjà dire « {0} of {1} »), sauf sur un lien partagé, qui se
lit toujours ici. L'avis ADR-0127 se tait pour la télé pilotée et, sans télé
pilotée, gagne « Piloter » sur téléphone quand l'autre appareil est une télé.
Prévu : mini-lecteur global, refonte de la
télécommande plein écran, avis ADR-0127 adapté, libellés « Lire sur Salon ».

**Phase 6 — Essais réels.** Téléphone Android (emulator-5556 / Pixel) contre
Android TV et webOS (simulateur), puis PC Windows en cible. Scénarios :
connexion, lancer depuis l'accueil / une fiche / « Continuer », passer l'intro,
enchaîner deux épisodes, changer de piste, télé éteinte en pleine lecture,
téléphone en arrière-plan puis retour, « Reprendre sur ce téléphone », séance
« Regarder ensemble » en cours. Apple TV/iPhone : fytroz.

*Commencée le 2026-12-03*, téléphone Android (émulateur Pixel 9 Pro) contre
Android TV (émulateur), serveur local construit depuis l'arbre de travail.
Extraits H.264 720p de deux épisodes (le décodeur de l'émulateur TV ne lit
pas la source 4K HEVC HDR). Passés : la liste montre la télé, connexion,
reconnexion à la télé retenue quand l'app revient au premier plan, lancer
depuis l'accueil et depuis une fiche (bouton « Reprendre S1 E2 · télé »),
mini-lecteur, télécommande (pause, ±10 s, barre de temps, fin à), pistes
audio et sous-titres, épisode suivant et précédent, enchaînement de E1 à E2
en fin d'épisode, « Reprendre ici » (la télé s'arrête, le téléphone reprend
à la même seconde, la télé montre l'avis ADR-0127), « Voir la fiche »,
« Arrêter la lecture », app de la télé tuée en pleine lecture (le
mini-lecteur s'en va, puis au bout de 30 s : « … ne répond plus. Les
lectures reviennent sur cet appareil. »).

Deux pannes trouvées et corrigées :

- **Lecture après +10 s restait en pause.** Pendant une recherche, la télé
  se disait « en tampon » même en pause ; le téléphone montrait alors le
  bouton pause, et l'appui voulu comme « lecture » envoyait « pause ». La
  phase publiée suit désormais la demande avant le moteur
  (`RemotePlayerPhase.of`) : en pause, une recherche reste « en pause ».
- **« Lecture sur … » ne s'effaçait jamais.** Un `SnackBar` avec action
  reste à l'écran jusqu'au toucher ; il couvrait le mini-lecteur puis le bas
  de la télécommande. Les deux messages de `remote_tv_playback.dart`
  s'effacent seuls (`persist: false`).

Vu, laissé tel quel : ouvrir le téléphone pendant que la télé démarre ne
reconnecte pas tout de suite ; la reconnexion se refait au retour au premier
plan, ou par le menu, comme prévu en 4.

Pas encore couvert : « Passer l'intro » (les extraits n'ont pas de marques
d'intro ; couvert par les tests), la question « Épisode suivant » à l'écran
(l'extrait finit trop vite ; couverte par les tests), séance « Regarder
ensemble » en cours, « Piloter » de l'avis ADR-0127, webOS et Windows en
cible.

**Plus tard (hors v1).** Commandes sur l'écran verrouillé du téléphone
(MediaSession Android / Now Playing iOS) ; boutons de volume du téléphone vers
la télé ; file d'attente « Lire ensuite ». Google Cast et AirPlay ne passent pas
par cette télécommande : ils ont la leur, pour les téléviseurs sans Onyx
(`docs/adr/2026-12-08-fytroz-diffusion-cast-et-airplay.md`).

## 7. Décisions à prendre (avec la proposition par défaut)

1. **Quelles télés.** *Décidé (Tsuky, 2026-12-03)* : toutes celles où le compte
   du téléphone est connecté, même sur un autre profil, sans condition de Wi-Fi
   (3.5). Un profil protégé par un code s'ouvre sur la télé sans le demander
   quand l'envoi vient d'un téléphone connecté à ce compte.
2. **Reconnexion à la réouverture de l'app.** *Proposé : automatique si la télé
   est joignable*, comme Spotify Connect.
3. **Lancer depuis le téléphone ouvre-t-il la télécommande plein écran ?**
   *Proposé : non*, seulement le mini-lecteur, pour qu'on continue de naviguer.
4. **Cibles de la fenêtre.** *Décidé* : les télés (Android TV, webOS, tvOS) ;
   PC et téléphones restent dans « Envoyer sur un appareil ».
5. **Libellé du menu.** *Proposé : « Piloter une télé » / « Control a TV ».*

## 8. Fichiers touchés (estimation)

Serveur : `remotecast/remotecast.go` (+ état), `handlers/remote_control.go`,
nouveau `handlers/remote_state.go`, `main.go` (routes), `handlers/capabilities`,
`i18n/en.go`, `contract/remote_state.json`, tests.

App : nouveaux `navigation/playback_launcher.dart`,
`services/remote_session.dart`, `models/remote_state.dart`,
`screens/player/hooks/use_remote_state_publisher.dart`,
`widgets/global/remote_mini_player.dart`,
`widgets/global/remote_tv_picker_dialog.dart` ; modifiés
`remote_control_inbox.dart`, `use_remote_control.dart`,
`remote_control_screen.dart`, `account_menu_panel.dart`, `account_menu.dart`,
`mobile_top_bar.dart`, `shell_desktop_header.dart`, `remote_playback_banner.dart`,
`main.dart`, `services/api/*` (appels), `server_capabilities.dart`, les ~14
appelants de `PlayerScreen`, `l10n/en.dart`, tests.

ADR : `docs/adr/2026-12-03-tsuky-le-telephone-pilote-la-tele.md` (transport en
long-polling, état publié par la télé, lanceur unique, toutes les télés où le
compte est connecté et bascule de profil).
