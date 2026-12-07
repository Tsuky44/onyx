# La raison d'attente d'une demande dit la date et la cause

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-06 (« mettre la date quand ça sort et
  dire que c'est pas dispo à cause de ça, des messages plus précis »). Vérifié par les tests du
  serveur ; **pas encore vu contre un vrai MediaHub et son gestionnaire de téléchargement**.
- **Date :** 2026-12-06
- **Portée :** `server/handlers/request_waiting.go` (nouveau), `server/calendar/release.go`,
  `server/handlers/mediahub.go`, `server/handlers/tmdb_requests.go`, `server/mediahub/lots.go`,
  `app/lib/screens/requests/widgets/request_progress_panel.dart`.
- **Complète** l'ADR-0089 (API d'intégration de MediaHub) et l'ADR-0073 (« Mes demandes »).

## Contexte

Quand rien ne se télécharge, MediaHub relaie la phrase de son gestionnaire : « Release non
disponible au téléchargement ». Elle ne dit ni pourquoi, ni jusqu'à quand. Le plus souvent le film
est encore en salle ou la saison n'a pas commencé, et Onyx le sait déjà : le calendrier lit chez
TMDB les sorties par canal (salle, numérique, physique) et les dates de diffusion.

## Décision

1. **Le serveur d'Onyx compose la phrase**, pour la liste (`GET /api/requests/mine`) et la fiche
   (`GET /api/requests/media/:id`). L'app affiche `waiting.message` comme avant ; rien ne change
   chez MediaHub.
2. **La cause d'abord, la prochaine recherche ensuite.** Film : « Au cinéma depuis le 18 novembre,
   sortie numérique le 20 janvier 2027 : aucune release avant. Prochaine recherche dans 42 min. »
   Selon ce que TMDB connaît : sortie en salle à venir, numérique ou Blu-ray annoncé, numérique pas
   encore annoncé (salle depuis moins de 90 jours), déjà sorti mais rien trouvé. Série : la saison
   demandée commence le…, est en cours (prochain épisode le…), ou est finie mais introuvable.
3. **Seule une raison liée à la sortie se réécrit** : `awaitingRelease`, une date attendue ou une
   prochaine recherche. Une demande pas encore partie, ou un gestionnaire injoignable, garde la
   phrase du compagnon, qui dit autre chose.
4. **Les sorties par canal** viennent de `calendar.PickReleaseDays` (pays de la langue, sinon
   États-Unis) et des caches du calendrier, avec un budget de 1,5 s : sans réponse de TMDB, la
   phrase se réduit à la date du compagnon ou à « Aucune release trouvée pour l'instant. », puis
   la prochaine recherche.
5. **Deux langues** : les phrases passent par `i18n.T` (FR, EN), les dates s'écrivent en toutes
   lettres, avec l'année quand elle n'est pas celle en cours.
6. **La fiche montre la raison entière** (six lignes au plus) ; la carte et le bandeau gardent
   leur coupe, la cause y vient en premier.

## Conséquences

- La date vient de TMDB, pas du gestionnaire : une release peut exister avant la sortie annoncée,
  ou tarder après. La phrase dit alors « mais aucune release trouvée pour l'instant ».
- Le nombre de tentatives du gestionnaire n'est pas relayé par MediaHub : il n'est pas dit.
- Seerr et OnyxHub ne donnent ni date ni prochaine recherche de cette façon : leur phrase reste.
