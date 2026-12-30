# Des notifications réglées par groupe, qui évoluent, et une cloche partagée

- **Statut :** accepté
- **Date :** 2026-12-25
- **Portée :** `server/notify`, `server/handlers/{notices,notices_api,notices_daily,notices_library,request_track}.go`,
  `server/push/live.go`, `relay/`, `packages/onyx_push`, `app/ios/{NotificationService,NoticeContent,OnyxLive}`,
  `app/lib/{services/notices,services/push,screens/settings/notifications,widgets/global/notices}`
- **Complète :** [2026-12-24-tsuky-notifications-web-push-et-relais-iphone](2026-12-24-tsuky-notifications-web-push-et-relais-iphone.md)
- **Contredit en partie :** 2026-12-08-fytroz-notifications-ancrees-et-cloche. La cloche n'est plus
  celle de l'appareil : elle suit le compte. Le design et le geste, eux, ne changent pas.
- **Contredit en partie par :** [2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes](2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes.md)
  (point 2 : plus de niveaux ni d'écarts personnels).

## Contexte

Onyx savait annoncer trois choses (une demande à traiter, le sort de la sienne, l'idée du soir), chacune
avec un interrupteur sur l'appareil. Il manquait les étapes entre « acceptée » et « disponible », la
sécurité du compte, la famille, la santé du serveur ; un ordinateur ou un navigateur n'avait que ce que
l'app ouverte disait elle-même ; et une personne qui gère le serveur pour ses proches ne pouvait rien
régler pour eux.

## Décision

1. **Le serveur tient tout.** `notify` connaît 36 sortes, réparties en sept familles, chacune avec un
   niveau (Essentiel, Équilibré, Tout), un texte, un parcours, des informations et des boutons. Le même
   `Notice` s'écrit dans la cloche et part au téléphone. L'aperçu des réglages montre l'exemple du serveur,
   jamais un texte recopié dans l'app.
2. **Des groupes, puis soi.** Un compte appartient à un seul groupe. Le groupe a un niveau et des
   exceptions par sorte ; la personne peut s'en écarter si le groupe le permet, et y revenir d'un bouton.
   Choisir un niveau efface les exceptions : « Essentiel » veut dire l'essentiel. Le silence, « pas pendant
   un film » et les appareils restent à la personne et ne viennent jamais du groupe.
3. **Une demande, une notification.** Le `thread` (`request:movie:603`) réunit les étapes, et chacune met
   à jour la notification sur place. Android le fait par identifiant ; sur iPhone, le serveur nomme le fil
   dans l'en-tête `Topic` du Web Push, que le relais remet à Apple (`apns-collapse-id`). Ce nom est un code
   propre à l'appareil (HMAC) : ni le relais ni Apple n'apprennent quel film est demandé. Il ne part pas
   vers Google, qui n'en garde que quatre par téléphone éteint et freine ces messages. Un pourcentage qui
   avance est `quiet` : il met à jour sans sonner ni redevenir non lu, et garde sur Android le canal de la
   notification affichée.
4. **La cloche est au compte.** Quatorze jours sur le serveur, une révision, un long-polling tant que l'app
   est vue. Ce que l'app dit de cet appareil (un téléviseur qui ne répond plus) reste local et se mêle à
   la liste. Un ordinateur ou un navigateur montre les nouvelles dans l'app ouverte.
5. **L'appui long.** Sur iPhone, l'extension `NoticeContent` dessine la carte (affiche, parcours avec les
   heures, informations) et pose les boutons de ce message. Sur Android, la même carte est une image de
   `BigPictureStyle`, le détail étant aussi donné aux lecteurs d'écran. Tous les boutons ouvrent l'app.
6. **Le direct de l'iPhone.** L'app à l'écran lance une activité quand la cloche dit qu'une demande se
   télécharge, et confie son adresse au serveur. Apple n'appelle aucun code de l'app pour la faire
   avancer : le message ne peut pas être chiffré. Il ne porte donc que `progress`, `step` et `eta` ; le
   relais refuse tout autre contenu. Le titre, l'affiche et les mots sont posés au départ, sur le téléphone.

## Écarté

- **Des réglages par appareil.** On les refaisait sur chaque téléphone, et un ordinateur n'en avait pas.
- **Un bouton qui agit sans ouvrir l'app.** Refuser demande un motif, regarder demande le lecteur, et
  Android 12 interdit de lancer l'app depuis un service. Un seul comportement, partout.
- **Lancer l'activité à distance (`push-to-start`).** Le titre passerait en clair par le relais et Apple.
- **Une vue Android à nous (`RemoteViews`).** Une palette de widgets réduite et une hauteur plafonnée ne
  laissaient de place ni à la grande affiche ni au parcours.

## Conséquences

- Un appareil dont le serveur tient les réglages s'abonne à `*` et ne filtre plus rien. Une app ou un
  serveur d'avant garde les trois interrupteurs et le relevé périodique ; l'app les montre encore pour ces
  comptes-là, en bas de la page « Notifications ».
- Le relais doit être redéployé pour le direct. Avant, il ne redit pas `live: true` : l'app éteint
  l'activité et n'en relance plus jusqu'à sa prochaine ouverture. Le reste fonctionne sans.
- Deux extensions de plus dans l'archive iPhone, signées comme `NotificationService` et sans droit
  particulier. `app/test/push_wiring_test.dart` vérifie qu'elles sont dans le projet Xcode, embarquées et
  signées.
- `NoticeContent` lie `UserNotificationsUI` par `OTHER_LDFLAGS`. Son `import` ne suffit pas : l'éditeur de
  liens retire un framework dont aucun symbole n'est appelé, iOS arrête alors l'extension au lancement et
  l'appui long ne montre qu'un cadre noir (version 1.3.16). La release le vérifie sur l'app construite.
- La catégorie `onyx_notice` est déclarée au lancement de l'app, puis revérifiée par l'extension avant
  chaque message (`PushCategory`). Déclarée par la seule extension, elle arrivait parfois trop tard et iOS
  montrait sa vue à lui, texte et affiche entière (version 1.3.18).
- L'affiche se garde sur le téléphone (`PushPoster` sur iPhone, `PosterCache` sur Android) et se redemande
  quand le réseau traîne. Retéléchargée à chaque étape, en cinq secondes au plus, elle manquait à une étape
  sur deux. Sur iPhone, la carte de l'appui long va la chercher elle-même si le message est arrivé sans
  elle. Côté serveur, une étape sans affiche reprend celle de l'étape d'avant, ou l'attend de TMDB.
- La mise à jour sur place demande de redéployer le relais. Avant, il ignore `Topic` et l'extension retire
  l'ancienne notification comme elle le faisait.
- L'essai d'une notification parle du dernier film ou de la dernière série du serveur, avec sa vraie
  affiche. Les titres inventés ne restent que pour une bibliothèque vide.
- Sur Android, l'affiche se montre entière (2026-12-29) : dans un carré transparent repliée, à gauche du
  parcours dépliée. En pleine largeur, il n'en restait qu'une bande, qu'Android rognait encore. La seule
  barre d'avancement est celle du système, visible aussi repliée ; l'étape en cours porte le pourcentage.
- Sans source pour les dire, trois idées des maquettes ne sont pas là : version française arrivée,
  meilleure qualité disponible, copie hors ligne terminée.
