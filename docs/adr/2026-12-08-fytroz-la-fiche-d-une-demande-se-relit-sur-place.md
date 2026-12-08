# La fiche d'une demande se relit sur place, et un MediaHub muet ne lui retire pas son suivi

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-08 (« quand on fait une demande, la
  page se rafraîchit entièrement », « la petite carte de suivi n'est pas apparue », Porco Rosso).
  Vérifié par les tests du serveur ; les tests de l'app sont écrits mais n'ont tourné qu'en CI
  (pas de Flutter sur le poste). **Pas encore vu sur un appareil.**
- **Date :** 2026-12-08
- **Portée :** `app/lib/screens/requests/request_detail_screen.dart`,
  `app/lib/screens/requests/widgets/request_progress_panel.dart`,
  `app/lib/services/api/my_requests.dart`, `app/lib/models/media_request.dart`,
  `server/handlers/tmdb_requests.go`, `server/handlers/mediahub.go`.
- **Complète** l'[ADR du 2026-12-06](2026-12-06-fytroz-mes-demandes-se-relit-sur-place-et-la-fiche-dit-ce-qui-est-vu.md),
  qui relisait « Mes demandes » sur place, pas la fiche.

## Contexte

1. **« Demander » rechargeait la fiche.** Après l'envoi, `_request` appelait `_retry`, qui vide la
   fiche relue (`_latest = null`) et repart d'un nouveau chargement : l'écran passait par son
   attente puis se reconstruisait en haut de page. Le correctif du 2026-12-01 (`fef03c07`, la fiche
   relue en silence par le suivi) n'avait pas touché à ce chemin, et l'ADR du 2026-12-06 ne
   relisait sur place que « Mes demandes ».
2. **La carte de suivi disparaissait sur un MediaHub lent.** Trois maillons la perdaient :
   - le serveur rendait `status: "unknown"` quand la disponibilité de MediaHub échouait
     (`Client.Timeout exceeded`), comme pour un titre jamais demandé ; la fiche n'affiche le suivi
     que d'un titre connu, et une relecture silencieuse effaçait ainsi la carte ;
   - juste après une demande, ce même « inconnu » laissait la fiche sans panneau de suivi, donc
     sans sondage : rien ne la relisait plus, la carte n'apparaissait jamais ;
   - `getRequestProgress` rendait `null` sur toute erreur Dio : un sondage raté valait « plus rien
     en route » et effaçait la carte d'une release, ou celle de son récap une fois arrivée.

## Décision

1. **Relecture sur place après une demande.** `_request` appelle `_refreshQuietly` et garde le
   bouton en attente jusqu'à la réponse. Une relecture demandée pendant une autre se relance après
   elle (`_refreshAgain`) : celle déjà partie ne connaît pas la demande. Les sections suivantes du
   `CustomScrollView` ont une clé, pour que l'arrivée du suivi ne décale pas leur état.
2. **Le serveur dit qu'il n'a pas pu demander.** `GET /api/requests/media/:id` porte un champ
   additif `companionUnreachable` quand MediaHub est réglé et n'a pas répondu
   (`titleAvailability`). L'app traite alors une relecture comme un échec et garde ce qu'elle
   montre ; au premier chargement, le suivi reste monté et sonde.
3. **Une demande partie de la fiche garde le suivi** (`_requested`), même si le compagnon tarde à
   dire « demandé ».
4. **Une panne du suivi n'est pas « rien en route ».** `getRequestProgress` ne rend `null` que pour
   403, 404, 501 et 503 (pas de suivi) ; le reste lève, et le panneau garde sa carte et réessaie au
   pas suivant.
5. **Le journal du serveur tait les requêtes que l'app abandonne** (`context.Canceled` dans
   `writeMediaHubFailure`, le `MediaHubRequests: ... context canceled` vu le 2026-12-08).

## Écarté

- **Garder côté app le dernier statut connu dès qu'une réponse dit « inconnu ».** Une demande
  retirée ailleurs dit aussi « inconnu » : sans le champ du serveur, l'app ne distingue pas un
  retrait d'une panne.
- **Allonger le délai du client MediaHub.** Il est déjà de 30 s (`httpx.Long`) ; la lenteur vient
  de MediaHub, qui interroge sorraa à chaque lecture.

## Conséquences

- Un serveur plus ancien ne rend pas `companionUnreachable` : la fiche se comporte comme avant face
  à une panne, mais ne se recharge plus après une demande.
- Côté MediaHub, rien n'est faux dans `GET /progress/:id` ni dans `finished` (lus le 2026-12-08) ;
  sa lenteur reste la cause première des délais dépassés.
- Tests : `TestASilentMediaHubIsToldApartFromATitleItDoesNotKnow` côté serveur,
  `app/test/request_tracking_in_place_test.dart` côté app.
