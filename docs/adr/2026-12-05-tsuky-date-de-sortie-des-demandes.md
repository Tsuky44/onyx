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

## Révision du 2026-12-07 : la date vient du calendrier de la raison d'attente

La fusion avec la raison d'attente précise de FyTrOz (`handlers/request_waiting.go`) laissait
deux lectures de TMDB qui pouvaient donner deux dates pour le même film (la sortie en salle dans
l'étiquette, la sortie numérique dans la phrase), et la phrase générique de l'app écrasait la
raison précise. Ce qui change :

- **`explainLotsWaiting` pose `releaseDate` sur chaque lot en route**, avec le jour dont parle la
  raison, lu dans le même calendrier (`movieWaitCause`, `showWaitCause`) : la sortie en vidéo à
  venir d'un film, sinon sa sortie en salle à venir ; pour une série, le début de la saison
  demandée, sinon son prochain épisode. Une demande sans raison d'attente (pas encore approuvée)
  reçoit aussi ce jour. Le calendrier est borné à 1,5 s : sans lui, le lot garde la date du
  compagnon (`waiting.releaseDate`, recopiée sur le lot) ou, à défaut, celle des affiches.
- **Le serveur décide** : l'app lit `releaseDate` du lot d'abord, `waiting.releaseDate` ne sert
  plus qu'avec un serveur plus ancien (remplace le point 3).
- **La date ne se dit qu'une fois** : quand la raison précise la nomme déjà (« Au cinéma
  depuis le 18 novembre, sortie numérique le 20 janvier : aucune release avant. »), le serveur
  pose `releaseInReason` sur le lot et l'étiquette reste « En attente ». Quand la raison n'en
  parle pas (« pas encore partie au téléchargement ») ou qu'il n'y en a pas, l'étiquette dit
  « Sortie le 20 janv. ». « Le téléchargement partira à sa sortie. » ne sert plus que sans
  raison d'attente (remplace le point 4). Seul le serveur sait ce que dit sa phrase : l'app ne
  cherche pas la date dans le texte.
- Les conséquences sur la nouvelle saison et sur le film déjà en salle ne tiennent plus quand
  le calendrier connaît le titre.
