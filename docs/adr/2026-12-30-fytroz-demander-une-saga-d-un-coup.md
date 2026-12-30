# Demander une saga d'un coup

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-30 (« met aussi un bouton pour tout dl d'un coup »).
  Vérifié par les tests du serveur ; les tests de l'app sont écrits mais n'ont pas tourné sur le poste où ils
  l'ont été (Flutter absent).
- **Date :** 2026-12-30
- **Portée :** `server/handlers/collection_request.go`, `app/lib/screens/library/saga_request.dart` et
  `saga_request_action.dart`, `app/lib/screens/requests/grouped_request.dart`.
- **Prolonge** les ADR 2026-12-08-fytroz-demander-une-liste-d-un-coup et
  2026-12-30-fytroz-la-saga-dans-la-recherche.

## Contexte

Une saga absente du serveur se demandait film par film, en ouvrant chaque fiche.

## Décision

1. **Une route, `POST /api/collection/:id/request`**, qui reprend l'envoi groupé des listes : même tri, même
   récapitulatif, même arrêt quand le compagnon refuse. Elle exige `request_media`.
2. **Seuls les titres absents partent.** Une saga ne contient pas de série à compléter : le choix « tout, même ce
   qui est là » des listes n'y a pas de sens.
3. **`scope` vaut `films` ou `all`.** Les ajouts de l'assistant (documentaires, films dérivés) ne partent que si
   le compte le choisit.
4. **L'app confirme avant d'envoyer**, avec le nombre de titres : huit films d'un coup pèsent sur le disque.
5. **Un titre en route porte « Demandé »** sur la page, et ne compte plus dans ce qui reste à demander. Sans rien
   à demander, le bouton disparaît.
6. **La capacité `collection_request`** cache le bouton sur un serveur plus ancien.

## Conséquences

- L'envoi et le récapitulatif sont partagés avec les listes (`sendGroupedRequest`). « Mes demandes » se relit
  désormais après un lot, ce que l'ADR des listes laissait de côté.
- La page ne sait pas d'avance ce qu'un autre compte a demandé : le récapitulatif le dit, puis l'affiche change.
