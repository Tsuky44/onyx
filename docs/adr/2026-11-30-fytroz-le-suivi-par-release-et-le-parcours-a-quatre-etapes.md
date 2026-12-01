# Le suivi d'une demande détaille chaque release, sur un parcours à quatre étapes

- **Statut :** accepté, demandé par l'utilisateur le 2026-11-30 (« le premier point c'est demandé,
  ensuite DL, ensuite import, ensuite dispo, et à chaque fois une barre de progression », la même
  chose dans Onyx et dans MediaHub). Côté serveur : `go vet` (Linux et Windows) et les tests du
  paquet `mediahub` passent ; les tests de `handlers` ne se construisent pas sous Windows et n'ont
  pas tourné sur cette machine. Côté app : écrit sans SDK Flutter sous la main, **ni `flutter
  analyze` ni `flutter test` n'ont tourné**, et rien n'a été vu sur un appareil ni contre un vrai
  MediaHub. La couverture des traductions a été rejouée par un script équivalent au test.
- **Date :** 2026-11-30
- **Portée :** `server/mediahub/transfer.go` (nouveau), `progress.go`, `types.go`, `lots.go`,
  `contract/mediahub/progress.json`, `requests_list_downloading.json`,
  `contract/requests_progress.json` (nouveaux), `contract/requests_mine.json`,
  `app/lib/models/request_transfer.dart` (nouveau), `request_progress.dart`, `my_request.dart`,
  `app/lib/screens/requests/request_stage.dart`, `request_transfer_words.dart` (nouveau),
  `widgets/request_journey_track.dart` (nouveau), `request_stepper.dart`,
  `request_progress_panel.dart`, `my_request_card.dart`, `requests_in_flight_strip.dart`.
  Dans MediaHub : `lib/download-managers/transfer.ts`, la route `/progress/:tmdbId` et les demandes
  de l'API v1.
- **Amende** l'[ADR de l'onglet Demandes](2026-11-30-fytroz-l-onglet-demandes-a-deux-vues-et-suit-ses-demandes.md),
  point 5 : le parcours n'est plus « demandée, approuvée, téléchargée, disponible ».
  **Lève** deux de ses « écartés » : la vitesse et le temps restant d'un téléchargement existent
  maintenant, dans la fiche.
- **Garde** l'[ADR-0089](0089-mediahub-compagnon-de-demandes.md) : Onyx ne parle jamais à sorraa,
  tout passe par MediaHub.

## Contexte

sorraa sait de chaque release où elle en est : en file dans le client, en téléchargement avec sa
vitesse et ses sources, en attente d'une place d'import, en cours de copie avec le fichier du
moment, en échec avec sa raison. MediaHub n'en gardait qu'un tiers et fondait toutes les releases
d'un titre en un seul pourcentage ; Onyx affichait donc une barre pour une saison de dix épisodes.

Trois défauts en découlaient. Pendant un import, sorraa compte le téléchargement terminé pour
entier : la fiche montrait une carte « Téléchargement 100 % » sans titre ni vitesse, qui restait
tant qu'un import était en échec. Un téléchargement qui échouait faisait disparaître la barre
sans un mot. Et le parcours d'une carte de « Mes demandes » s'arrêtait à « téléchargée », alors
qu'un import peut durer autant que le téléchargement.

## Décision

1. **Quatre étapes, les mêmes partout :** demandé, téléchargement, import, disponible
   (`RequestTimeline`). Une demande en attente d'une décision n'a pas passé la première ; une
   demande approuvée attend à la deuxième qu'une release soit prise.
2. **Le trait qui part de l'étape en cours est sa barre de progression**
   (`RequestJourneyTrack`) : plein avant, vide après. Le même dessin sert la carte d'une demande,
   le bandeau de l'onglet et chaque release de la fiche. L'état d'un point se lit à sa forme autant
   qu'à sa couleur : coché, plein, cerclé avec un cœur, cerclé avec une pause, croix, creux.
3. **MediaHub décide, Onyx relaie, l'app dessine.** MediaHub range chaque release sur le parcours
   (`step` : `download` ou `import` ; `state` : `active`, `waiting`, `stuck`, `failed` ;
   `progress`) et rend tout ce que sorraa en dit. Le serveur ne recalcule rien : la réponse de
   `GET /progress/:tmdbId` arrive à l'app telle quelle, épinglée par
   `TestMediaHubContractProgressRelaysEachReleaseUntouched`.
4. **Une carte par release dans la fiche** (`RequestProgressPanel`) : son nom, sa saison et son
   épisode, son étape en clair, son parcours, ses chiffres, le fichier en cours de copie ou la
   raison d'un blocage, l'indexeur et le client. Le sondage passe de 5 à 2 secondes pendant un
   import, le pas de l'interface de sorraa.
5. **Les nombres arrivent bruts** (octets, secondes) et se mettent en forme dans la langue de
   l'app (`RequestTransferWords`, `formatBytes`). Le résumé d'avant, lui, reste des chaînes déjà
   formées par MediaHub.
6. **Une demande porte le résumé de son titre** (`transfer` : étape, état, avancement, nombre de
   releases), que MediaHub lit en un appel pour toute la liste. Sans lui (Radarr, Sonarr, Seerr,
   OnyxHub), le parcours se lit du statut et de `progress`, comme avant.
7. **Le résumé d'avant reste** (`download`, `imports`) pour les compagnons qui ne détaillent pas
   leurs releases : la fiche le pose sur le même parcours.
8. **Le suivi est en direct, de bout en bout** (ajouté le 2026-12-01). Un film téléchargé en
   moins de deux minutes restait affiché « Bloqué, 0 % » jusqu'à ce qu'on rouvre la fiche. Trois
   causes, trois réponses :
   - sorraa ne relit un téléchargement en file, en pause ou sans source que toutes les deux
     minutes : tant que quelqu'un regarde, MediaHub lui demande un suivi rapproché
     (`GET /grabs/{id}?watch=true`), et sorraa interroge alors son client toutes les 5 secondes ;
   - la fiche ne relisait que le suivi, pas son propre état : `RequestProgressPanel.onChanged`
     la prévient quand une release part, change d'étape ou arrive, et elle se relit sans repasser
     par son chargement (`_refreshQuietly`). Le statut et « Lire » suivent sans qu'on la rouvre ;
   - « Mes demandes » et le bandeau ne se relisaient qu'à l'ouverture : `LiveRefresh` les relit
     toutes les 5 secondes tant qu'une demande est en route et qu'on les regarde.
9. **Ce qui est arrivé reste dix heures, avec le temps mis à chaque étape** (2026-12-01). La
   carte s'effaçait dès l'import fini, et Onyx ne dit « disponible » qu'une fois le fichier
   indexé par sa bibliothèque (ADR-0085) : entre les deux, plus rien à l'écran. MediaHub rend
   maintenant les releases arrivées dans `finished`, à part de `transfers`, avec `recap` (attente,
   téléchargement, import, total, en secondes). La fiche garde donc sa carte sur un titre
   disponible. Sa dernière étape suit la bibliothèque d'Onyx : « Ajout à la bibliothèque » tant
   qu'elle indexe, « Disponible » quand le titre est lisible, « Importé » si elle ne le voit
   toujours pas dix minutes après.
10. **Un import déjà fini se regarde tout de suite** (2026-12-01). Le moniteur attendait quinze
    secondes après `media.imported`, le temps qu'un déplacement de Radarr ou Sonarr se termine.
    sorraa n'annonce un import qu'une fois le fichier placé et vérifié : MediaHub le dit
    (`settled`), et le moniteur regarde après deux secondes (`NudgeSettledImport`). Sa propre
    garde reste : deux regards à cinq secondes d'écart qui voient la même taille.
11. **Sans release à télécharger, le parcours s'arrête entre « Demandé » et
    « Téléchargement »** (2026-12-01), dans « Mes demandes » comme dans la fiche, la raison du
    compagnon dessous (`RequestStepState.awaited`). La carte allumait « Téléchargement » alors
    que rien ne se téléchargeait, et la fiche écrivait la même raison dans un cadre
    « Importation » : ce cadre (`RequestImportNotice`) est retiré.
12. **Qui règle le serveur relance un import échoué depuis la carte** (2026-12-01) :
    `POST /api/requests/transfers/:id/import`, réservé à `manage_settings` comme le choix d'une
    release (ADR-0098), que MediaHub relaie à sorraa (`POST /grab-actions`, action `import`,
    qui remet en file sans attendre la copie). MediaHub exige en plus que le compte gère les
    téléchargements chez lui (`can.retryImport`).
13. **Le récap reste aussi dans « Mes demandes »** (2026-12-01). La carte d'une demande se
    réduisait à la pastille « Disponible » à l'instant où le titre arrivait : le temps mis ne se
    lisait que dans la fiche. Une demande passée disponible depuis moins de dix heures porte
    `arrived` (le nombre de releases arrivées, l'heure de la dernière, `recap`), que MediaHub
    tire des mêmes releases que `finished` : la carte garde son parcours, quatre étapes
    franchies, le récap dessous, et passe en tête des « Terminées ». À plusieurs releases (les
    épisodes d'une saison), téléchargements et imports se chevauchent : le récap va de la
    première prise à la dernière arrivée, sans les séparer. Le lot ne le garde que s'il est
    entièrement disponible (`GroupLots`).

## Écarté

- **Onyx qui lit sorraa lui-même.** Plus direct, mais deux clients pour un même gestionnaire, et
  des droits à refaire : MediaHub sait déjà qui peut lire quoi.
- **Recalculer l'étape dans l'app à partir du statut de sorraa.** La règle existerait en trois
  endroits (sorraa, MediaHub, Onyx) et divergerait au premier statut ajouté.
- **Garder « Approuvée » comme étape.** L'approbation est une décision, pas un travail : elle se
  dit par l'état de « Demandé » (en attente) et par la phrase de la carte.
- **Pousser les changements du serveur vers l'app.** Un canal ouvert en permanence (WebSocket,
  SSE) pour quelques demandes en route : le sondage ne tourne que tant qu'on regarde
  (`OnScreenState`) et ne coûte rien le reste du temps.
- **Garder le récap sans limite de temps.** MediaHub le calcule à la demande à partir des
  releases de sorraa et d'une heure de fin de téléchargement qu'il ne garde qu'en mémoire : le
  montrer pour toujours demanderait de l'écrire en base à l'arrivée. Dix heures, comme la fiche.
- **Sonder la fiche en entier à chaque pas.** Sa lecture interroge TMDB et le compagnon : le
  suivi seul est sondé, et la fiche ne se relit que lorsqu'il change de nature.

## Conséquences

- sorraa garde l'heure de fin d'un téléchargement mais ne la rend pas par son API. MediaHub la
  note au passage et en mémoire : si personne ne regardait pendant l'import, ou après un
  redémarrage de MediaHub, le récap dit « Téléchargement et import » ensemble. La rendre dans
  l'API de sorraa (`downloadedAt`, que MediaHub lit déjà s'il arrive) lèverait cette limite.
- Dans « Mes demandes », seules les demandes passées disponibles depuis moins de dix heures
  interrogent sorraa pour leur récap (gardé 30 secondes chez MediaHub, relu dès que sorraa
  annonce un import). La liste ne se relit plus seule une fois tout arrivé : si ce résumé
  manque à la lecture qui voit le titre arriver (sorraa lent, 1,5 s au plus), il n'apparaît
  qu'à la relecture suivante.
- La fiche d'un titre disponible sonde une fois son suivi, puis s'arrête s'il n'y a rien en
  route : seul le récap d'une release arrivée y reste, il ne bouge plus.
- Un compagnon d'avant le suivi par release comptait pour entier un téléchargement terminé qui
  attendait son import : la fiche en tirait une seconde carte « Téléchargement 100 % » sans
  titre, au-dessus de celle de l'import. À 100 %, le résumé n'est plus dessiné au téléchargement.
- `RequestStepState` gagne `stuck` et `failed`. `RequestStepper` prend l'étape du compagnon et
  l'avancement de l'étape ; son dessin vit dans `RequestJourneyTrack`.
- Un état ou une étape que l'app ne connaît pas encore se lit « en cours » : le parcours reste
  dessiné. La lecture ne lève jamais d'exception sur un champ absent ou d'un autre type, parce
  qu'elle tourne dans une minuterie.
- Une release en échec de téléchargement reste visible 24 heures, tant que rien de plus récent
  n'a été pris pour le même film, saison ou épisode (règle de MediaHub).
- `contract/requests_progress.json` épingle ce que le serveur rend à l'app ; le test Dart lit
  aussi l'exemple de MediaHub (`contract/mediahub/progress.json`).
- Le pas du sondage de la fiche suit ce qui se passe : 2 secondes pendant un import, 3 tant
  qu'une release est en route, 5 sinon. De retour sur l'écran, la lecture part tout de suite.
- Après la fin du suivi, la fiche se relit encore à six sondages : le compagnon met quelques
  secondes à dire « disponible ».
- `MediaRequestsProvider.refreshMine` ne prévient les écrans que d'un vrai changement : relu
  toutes les 5 secondes, il redessinerait sinon tout l'onglet pour rien.
- Une relecture silencieuse ne rejoue pas la cascade d'arrivée de « Mes demandes » : sa clé
  ne change qu'à un rechargement demandé.
- Tests : `live_refresh_test.dart` (pas régulier, arrêt, panne), `request_transfer_test.dart`
  (lecture, mots, fiche large, téléphone, résumé d'avant, fin du suivi),
  `my_requests_test.dart` (parcours, étape du compagnon), `api_contract_test.dart`,
  `server/handlers/mediahub_contract_test.go`, `server/mediahub/mediahub_test.go`.
