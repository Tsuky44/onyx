# Le stockage d'Onyx fonctionne comme celui de MediaHub

- **Statut :** accepté. Écrit sans Flutter sur la machine : ni compilé ni vu à l'écran, les tests sont à passer en CI.
- **Date :** 2026-12-01, complété le même jour (ligne d'outils, fond des lignes, volet, échecs de suppression)
- **Auteur :** fytroz
- **Portée :** `app/lib/screens/settings/storage/`, `app/lib/screens/settings/pages/storage_page.dart`,
  `app/lib/models/storage_admin.dart`, `app/lib/services/api/storage_admin.dart`, l'échéance par appel
  d'`ApiClient` (`receiveTimeoutKey`), `server/handlers/admin_storage*.go`, `server/mediahub/removals.go`,
  `POST /library/removals` et `/library/removals/requests` de MediaHub.
- **Prolonge** l'[ADR-0115](0115-le-stockage-se-gere-aussi-depuis-l-administration.md), qu'elle corrige sur
  le tri, les filtres et la suppression.

## Contexte

L'ADR-0115 avait apporté le gestionnaire de stockage dans l'app avec ses propres règles : un filtre « pas
regardé depuis », quatre tris, une suppression à la fois. L'administrateur passe de l'un à l'autre et veut
le même fonctionnement des deux côtés, sélection multiple comprise, avec une interface d'Onyx.

## Décision

**Le fonctionnement est celui de MediaHub, à l'identique** (`StorageManager`, `useStorageItems`,
`storage-filters`, `storage-list`) :

- Films ou Séries, un type à la fois ; recherche par titre (350 ms) ; filtres Regardé, Demandé, Ajouté et
  Taille, cumulables, mêmes modes, mêmes libellés ; tri par colonne en trois temps ; paquets de 100.
- **Les mois sont ceux du calendrier**, débordement de fin de mois compris (31 mars moins un mois : 3 mars),
  comme `setMonth`. L'ancien filtre d'Onyx tombait sur le même jour, mais à minuit.
- **« Regardé » ne retombe plus sur la date d'ajout.** L'ADR-0115 mesurait l'oubli depuis l'ajout pour un
  titre jamais lancé ; MediaHub en fait un « jamais », et l'ajout est un filtre à part.
- **Le tri est stable** et une date absente vaut moins l'infini.
- **La sélection se vide** quand on change d'onglet, de recherche, de tri ou de filtre : on ne supprime
  jamais ce qu'on ne voit plus. « Tout sélectionner » ne prend que les lignes affichées.
- **Une suppression groupée va titre par titre**, sur une liste figée à l'ouverture ; un échec n'arrête pas
  la suite ; « Interrompre » termine le titre en cours. L'espace libéré se compte sur le poids de la liste :
  le gestionnaire a souvent déjà effacé les fichiers, et Onyx n'en compterait rien.
- **La case « Arrêter le suivi (recommandé) »** se recoche à chaque ouverture. Elle n'apparaît que si le
  serveur annonce `tracking_choice` ; décochée, la suppression part avec `stop_tracking=false`.
- **Un titre en cours de lecture** (`playing_by`) ne se supprime pas, seul comme en groupe. Le serveur reste
  l'arbitre (`409`) : la liste a pu vieillir. MediaHub a la règle mais n'a pas l'information (`isPlaying` y est
  toujours faux avec Onyx) : c'est Onyx qui la rend effective.
- **Toutes les demandes sont lues, jusqu'à la dernière.** L'écran des demandes s'arrête à trois cents ; ici, un
  titre dont la demande manque passerait pour « jamais demandé ». Liste incomplète : `requests_available` est
  faux. Une demande sans demandeur (compte supprimé) compte.

**Ce qui s'en écarte, et pourquoi :**

- La **raison de chaque échec** se lit (MediaHub ne donnait que leur nombre) ; le résultat met les échecs en
  tête.
- Sans les demandes (MediaHub muet ou absent), le filtre et le tri « Demandé » **se taisent** au lieu de
  garder toute la bibliothèque sous « jamais demandé ».
- Une date de 360 à 364 jours se lit « il y a 1 an » (MediaHub écrit « 0 an »).
- **Une suppression groupée s'arrête quand le serveur ne répond plus** (90 s, connexion coupée). MediaHub attend
  sans échéance ; continuer ferait partir le titre suivant alors que le premier s'efface peut-être encore, par
  exemple derrière une analyse de la bibliothèque.
- Un échec relit la liste. L'ouverture du détail, elle, ne la relit pas.
- Revenir sur un onglet ou un filtre repart de cent lignes : MediaHub gardait les paquets déjà chargés.
- Le résultat d'une suppression groupée s'affiche même quand tout a échoué.
- Pas de bouton « Synchroniser les dates » : il n'a pas d'effet quand Onyx est la médiathèque.
- **Le Go du filtre de taille reste celui de MediaHub (1024³)** pour que le même filtre rende les mêmes
  titres, alors que `formatBytes` écrit en base 1000 : un titre affiché 10,2 Go n'est pas dans « 10 Go et
  plus ».

**L'interface est neuve :**

- La page prend la largeur du volet des réglages (1240 px au plus) au lieu de leur colonne de 820 px, et
  porte son propre défilement : liste paresseuse, lignes de hauteur égale mesurées sur une ligne témoin.
  Elle ne peut donc pas être une section empilée sous une autre page.
- Le poids total, sa barre de répartition et deux tuiles Films / Séries, qui sont les onglets.
- Filtres en puces, recherche, sélection et tri restent épinglés en haut. Un tableau au-delà de 760 px, des
  lignes en dessous, avec les mêmes trois boutons de tri.
- **La ligne d'outils** porte les puces, la recherche à leur droite, « Actualiser », puis les résultats tout à
  droite (`StorageToolbarFlow`). La recherche prend la place qui reste, de 236 à 360 px ; quand elle manque, la
  ligne se replie au lieu de tronquer. Un rendu à part : ce qui reste dépend de la largeur réelle des puces.
- **Une ligne n'a qu'un fond** (`StorageRowSurface`), arrondi, case et corbeille comprises : cochée l'emporte
  sur ouverte, qui l'emporte sur survolée, sans jamais en superposer deux. Le trait de séparation est hors de
  lui, et l'air entre deux fonds ouvre la ligne au lieu de perdre le clic.
- Le détail se pose à droite dès 940 px de volet (une fenêtre de 1280 px), s'ouvre en écran sinon, et
  toujours sur un téléviseur.
- **Le volet glisse et se montre en poussant la liste** (`StorageDock`, 260 ms, 200 ms à la fermeture ;
  instantané sous « réduire les animations »). Il reste affiché, sans répondre, le temps de partir ; d'un titre
  à l'autre, un fondu. La liste garde ses widgets d'une image à l'autre et ne refait que la mise en page de ce
  qui se voit. La ligne ouverte ne bouge pas : le défilement se corrige pendant la mise en page
  (`StorageScrollAnchor`), pas une image après.
- La confirmation, l'avancement et le résultat d'une suppression groupée tiennent dans un seul volet.
- **Une fenêtre qui supprime ne se referme pas.** Le refus passe par `popDisposition` de la route, que lisent
  `maybePop`, le geste d'iOS, Échap et `TvBack` : pas de `PopScope` de plus. Refermée de force (déconnexion),
  la suppression groupée s'arrête après le titre en cours et un message dit combien sont partis.
- **Une suppression ne part que chez le serveur dont la liste vient** : si l'app a changé de compte
  entre-temps, le même numéro y est un autre titre. Une page appartient à un compte et à une adresse, et n'en change jamais :
  l'autre compte a sa propre page, sans sélection ni titre ouvert, et une fenêtre restée de l'ancienne refuse
  pour toujours. Comparer au compte de la dernière lecture ne suffisait pas : l'échec relisait la liste chez le
  nouveau serveur, et le second appui passait.
- **Le résultat d'une suppression ne passe pas par la fenêtre.** Elle peut être refermée de force, ou passer sous
  une autre (mise à jour, notification) : ce qui est supprimé quitte la liste et se dit quand même, et elle ne
  ferme qu'elle-même.

**Côté serveur et MediaHub :**

- `POST /library/removals`, dont la suppression d'Onyx dépend depuis l'ADR-0128, n'était que sur la branche
  `tsuky` de MediaHub. Elle est reprise sur `FyTrOz` : sans elle, toute suppression finissait en `502`.
- **Garder le suivi passe par une route à part**, `POST /library/removals/requests`, et non par un champ de
  plus : un MediaHub qui ne la connaît pas répond `404` et rien ne part, là où il ignorerait le champ et
  retirerait le titre du gestionnaire contre l'avis de l'administrateur. Elle s'annonce dans le ping
  (`removal-keep-tracking`), d'où `tracking_choice`.
- Suivi gardé, le gestionnaire n'efface rien : Onyx vérifie qu'il peut écrire (`CheckErasable`) avant
  d'oublier les demandes.
- **Le `409` d'un titre en lecture tombe avant tout appel à MediaHub.** Une saison n'est protégée que par ses
  propres épisodes. Une lecture passée sur un autre appareil, ou muette depuis trop longtemps, ne compte pas.

**Pourquoi la suppression ne marchait pas (2026-12-01) :**

- **L'explication n'arrivait pas** : toute réponse d'échec était un `502`, dont Cloudflare remplace le corps. Elle
  est désormais un `424` (voir l'ADR
  [2026-12-01-fytroz-une-dependance-en-panne-repond-424](2026-12-01-fytroz-une-dependance-en-panne-repond-424.md)).
- **Un MediaHub sans `POST /library/removals` se dit avant l'appui** : la liste porte `deletion_blocked`, la page
  montre un bandeau et grise chaque suppression d'un titre qui a un TMDB. Le ping (`library-removals`) le dit ;
  muet là-dessus, un `GET` sur la route tranche (`405` : elle existe ; `404` : elle manque), parce que la branche
  `tsuky` a la route sans l'annoncer. Une clé absente ou refusée et un compte sans le droit se disent de même ; un
  proxy qui répond à la place de MediaHub ne bloque rien, l'essai tranche. Rien d'autre n'est sûr avec un tel MediaHub : sa suppression de demandes ne
  retire pas le titre de sorraa, qui le retéléchargerait (ADR-0128).
- **L'échéance de 60 s d'Onyx n'avait jamais servi non plus** : le client HTTP commun coupait à 30 s. La
  suppression a le sien (`httpx.Unhurried`), borné à 80 s, entre ce que MediaHub laisse à sorraa (60 s) et les 90 s
  de l'app.
- **MediaHub coupait sorraa à 15 s**, et sorraa s'arrêtait alors au milieu : des fichiers effacés, le titre toujours
  suivi. Le remède est chez eux, sur des branches à fusionner : 60 s pour sorraa dans MediaHub, et un retrait
  commencé qui va à son terme, suivi arrêté d'abord, dans sorraa.
- **Une issue inconnue n'est plus un échec** (`uncertain`) : MediaHub qui ne répond pas à temps, la page d'un proxy,
  une réponse qui ne nomme aucun gestionnaire. « Rien n'a été supprimé » ne s'écrit que quand c'est certain.
- **Une suppression confirmée va à son terme** même si l'app ou un proxy raccroche, et un titre ne se supprime
  qu'une fois à la fois (`409`). Un titre que le moniteur a oublié pendant que sorraa l'effaçait compte comme
  supprimé ; sans retrait chez le gestionnaire, il ne prouve rien (disque démonté) et reste un `404`.
- **Un retrait ne suit pas une redirection qui change sa méthode** (`301` d'un `POST`) : il devenait un `GET`, dont
  la réponse pouvait se lire comme un retrait.
- **Une adresse MediaHub sans clé n'efface rien** : ce n'est pas « pas de MediaHub ».
- **Qui regarde une version d'un film protège les autres** : MediaHub retire le film par son TMDB, et le
  gestionnaire en efface tous les fichiers.
- **Une saison gardée avec le numéro 0** prend celui de son titre, sans quoi sorraa effaçait les épisodes spéciaux
  à la place de « Saison 4 ».
- **Seerr** : une panne (autre qu'un `404`) au moment d'effacer arrête tout, au lieu d'effacer un titre que Radarr
  ou Sonarr suit encore.

**L'échéance de 90 s de la suppression n'avait jamais servi** : l'intercepteur d'`ApiClient` repose 30 s sur
chaque appel, quoi que dise `Options.receiveTimeout`. La suppression la demande désormais par
`extra[ApiClient.receiveTimeoutKey]`. Les autres appels qui écrivent une échéance dans `Options` (affiches
proposées, synchronisation Emby, santé d'une session HLS) restent à 30 s : c'est un autre changement.

## Conséquences

- Les réglages « Type », « Pas regardé depuis » et « Trier par » de l'ADR-0115 disparaissent, avec les tris
  « oubli », « ajout » et « titre ».
- Une suppression groupée bloque l'app le temps qu'elle dure, comme la fenêtre de MediaHub : jusqu'à une
  minute par titre si Sonarr est lent.
- Un serveur plus ancien garde le fonctionnement d'avant : pas de case, pas de « en lecture », le reste à
  l'identique.
- La logique (filtres, tri, sélection, déroulé groupé) est pure et testée sans écran :
  `storage_query_test`, `storage_browser_test`, `storage_bulk_delete_test`.
