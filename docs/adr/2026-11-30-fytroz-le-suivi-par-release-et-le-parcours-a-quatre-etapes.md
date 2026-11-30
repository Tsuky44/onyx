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

## Écarté

- **Onyx qui lit sorraa lui-même.** Plus direct, mais deux clients pour un même gestionnaire, et
  des droits à refaire : MediaHub sait déjà qui peut lire quoi.
- **Recalculer l'étape dans l'app à partir du statut de sorraa.** La règle existerait en trois
  endroits (sorraa, MediaHub, Onyx) et divergerait au premier statut ajouté.
- **Garder « Approuvée » comme étape.** L'approbation est une décision, pas un travail : elle se
  dit par l'état de « Demandé » (en attente) et par la phrase de la carte.
- **Relire « Mes demandes » en continu.** La liste se relit toujours à l'ouverture, au retour
  d'une fiche et après une décision : son parcours peut dater. Un sondage de fond touche le
  cycle de vie de plusieurs écrans et n'a pas pu être essayé ici ; il reste à faire.

## Conséquences

- `RequestStepState` gagne `stuck` et `failed`. `RequestStepper` prend l'étape du compagnon et
  l'avancement de l'étape ; son dessin vit dans `RequestJourneyTrack`.
- Un état ou une étape que l'app ne connaît pas encore se lit « en cours » : le parcours reste
  dessiné. La lecture ne lève jamais d'exception sur un champ absent ou d'un autre type, parce
  qu'elle tourne dans une minuterie.
- Une release en échec de téléchargement reste visible 24 heures, tant que rien de plus récent
  n'a été pris pour le même film, saison ou épisode (règle de MediaHub).
- `contract/requests_progress.json` épingle ce que le serveur rend à l'app ; le test Dart lit
  aussi l'exemple de MediaHub (`contract/mediahub/progress.json`).
- Tests : `request_transfer_test.dart` (lecture, mots, fiche large, téléphone, résumé d'avant),
  `my_requests_test.dart` (parcours, étape du compagnon), `api_contract_test.dart`,
  `server/handlers/mediahub_contract_test.go`, `server/mediahub/mediahub_test.go`.
