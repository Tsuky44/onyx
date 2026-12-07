# La date de sortie des demandes vient de TMDB, posée par Onyx

- **Statut :** accepté. Couvert par les tests du serveur et de l'app ; **pas encore regardé
  tourner sur un serveur déployé**.
- **Date :** 2026-12-05
- **Portée :** côté serveur, `mediahub/posters.go`, `mediahub/lots.go` (champ `releaseDate` des
  lots de `GET /api/requests/mine` et `/all`), `handlers/request_posters.go`, contrat
  `contract/requests_mine.json`. Côté app, `models/my_request.dart`,
  `screens/requests/request_stage.dart` (bandeau « Vos demandes en cours »).

## Contexte

Demande de l'utilisateur : dans le bandeau « Vos demandes en cours », un film ou une série pas
encore sortis doivent dire leur date de sortie. L'app lisait `waiting.releaseDate`, que MediaHub
envoie quand Radarr ou Sonarr attendent une sortie. Avec sorraa, MediaHub n'en envoie jamais :
sorraa ne connaît pas de date, et quand sorraa donne lui-même la raison d'attente, MediaHub met
`releaseDate` à `null`. Le bandeau n'avait donc rien à montrer.

## Décision

1. **Onyx pose la date de TMDB sur les lots encore en route** (ni disponibles ni refusés), dans
   un champ `releaseDate` (AAAA-MM-JJ) : la date du film, ou la première diffusion de la série.
   Elle vient de la fiche TMDB que la recherche garde déjà un jour (`cachedTMDBTitleRow`).
2. **Le complément des affiches (`mediahub.Posters`) la lit dans le même appel** : il ne fait
   jamais attendre la liste, met en file ce qu'il ne sait pas et la lecture suivante l'a (la
   liste est relue toutes les 5 s). Ce qu'il trouve se garde **un jour** au lieu d'une semaine,
   pour qu'une date annoncée entre-temps arrive le lendemain.
3. **Une date que le compagnon donne déjà reste la sienne**, côté serveur comme côté app
   (`waiting.releaseDate` passe devant) : MediaHub donne la sortie en vidéo, plus juste que la
   sortie en salle de TMDB.
4. **L'app ne montre que l'avenir** : « Sortie le 18 déc. » à droite du titre, du jour même
   compris, tant qu'aucune release n'est en route ; la phrase dessous devient « Le
   téléchargement partira à sa sortie. ». Une date passée n'affiche rien.

## Conséquences

- Fonctionne avec tous les compagnons (MediaHub avec sorraa ou Radarr/Sonarr, OnyxHub, Seerr),
  dès que le serveur a une clé TMDB.
- La nouvelle saison d'une série déjà diffusée n'a pas de date ici : TMDB ne donne que la
  première diffusion de la série.
- Un film déjà sorti en salle mais pas encore en vidéo n'affiche pas de date si le compagnon
  n'en donne pas.
- Il faut déployer le serveur pour que l'app reçoive la date ; un serveur plus ancien n'envoie
  pas le champ, et l'app garde son affichage d'avant.
