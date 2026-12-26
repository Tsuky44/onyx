# Des idées pour ce soir

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-25, révisé le même jour après un premier
  essai chez lui (la première version, v1.3.14, proposait un seul film). Vérifié par les tests du
  serveur et de l'app ; la notification n'a pas été essayée sur un téléphone.
  Point 9 remplacé le 2026-12-26 : elle est partie chaque soir, en trois exemplaires.
- **Date :** 2026-12-25
- **Portée :** `server/tonight/`, `server/handlers/tonight.go`, `server/indexer/title_traits.go`,
  `server/notify/`, `server/background.go`, migrations 49 et 51 ; dans l'app,
  `providers/tonight_provider.dart`, `screens/home/home_tonight_card.dart`.
- **Prolonge** l'ADR 2026-12-24-tsuky-notifications-web-push-et-relais-iphone.

## Contexte

Onyx ne proposait rien de lui-même. L'assistant recommande des titres, mais il faut l'ouvrir, lui
écrire, et que l'administrateur ait réglé un service d'IA. « À découvrir » tire au hasard.

La première version proposait un film, d'après les genres des vingt derniers titres vus, séries
comprises. À l'usage : « L'Échange, parce que vous avez regardé You ». Un film justifié par une série, sur
un genre commun, ne ressemble pas à une recommandation. L'utilisateur a demandé des films d'après les
films, des séries d'après les séries, deux ou trois idées, et un choix fondé sur tout l'historique.

## Décision

1. **Trois idées : un film, une série, puis ce que le compte regarde le plus.** Un serveur sans séries
   donne trois films, et l'inverse. Chaque idée a sa place (`slot`) : en changer une ne bouge pas les
   autres.
2. **Un film s'explique par un film, une série par une série.** « Parce que vous avez regardé X »
   n'apparaît que si la ressemblance est réelle (la moitié des genres, ou le même réalisateur, ou la même
   saga, ou plusieurs sujets).
3. **Tout l'historique compte** (`tonight/history.go`). Un titre récent pèse trois fois plus qu'un titre vu
   il y a des années. Un film revu et une série suivie longtemps pèsent davantage ; un film laissé avant
   les deux tiers depuis un mois, ou une série arrêtée après un ou deux épisodes, pèsent contre.
4. **On connaît mieux les titres** (`title_traits`). Au-delà des genres : réalisateurs ou créateurs,
   premiers rôles, sujets, saga, langue, note et nombre de votes, lus chez TMDB par la tâche de fond qui
   lisait déjà genres et âges. TMDB n'apprend que le numéro d'un titre, jamais qui l'a vu.
5. **Le choix** (`tonight/taste.go`). Le profil mesure ce que la personne regarde *plus que ce que le serveur
   offre* : un drame ne dit rien là où la moitié du catalogue en est. Les soixante mieux placés sont ensuite
   comparés un à un à l'historique. La note du public et les listes du compte ajoutent un peu. Le tirage ne
   se fait plus qu'entre les ex aequo de tête.
6. **Une saga se propose dans l'ordre.** Jamais le troisième film à qui n'a pas vu le deuxième.
7. **Les mêmes idées partout, toute la journée** (`tonight_ideas`). La journée commence à 6 h. « Autre idée »
   et « Déjà vu » en donnent une autre ; « Déjà vu » sur une série marque tous ses épisodes. Un titre proposé
   ne revient pas avant trente jours, sauf s'il ne reste rien d'autre.
8. **Ni vu, ni commencé, ni hors de l'âge.** La limite d'un profil enfant s'applique au choix et à chaque
   relecture.
9. **Une notification de temps en temps, avec un seul titre** : le premier de l'accueil, un film tant que le
   serveur en a un. La toucher ouvre sa fiche. Elle suit les réglages du compte (ADR
   2026-12-25-fytroz-notifications-par-groupes).
   - **De trois à six jours entre deux**, tirés à chaque fois, entre 19 h et 22 h dans le fuseau du serveur (`TZ`).
   - **Jamais dans les deux heures qui suivent une autre notification**, ni pendant le silence ou un film : elle
     attend la fin de la soirée, ou un autre soir.
   - **Seulement pour le compte ouvert dans l'app** (`current_account`). Un téléphone s'abonne pour chacun de ses
     comptes, et chacun a ses idées : trois comptes en envoyaient trois à la même heure, dont deux que
     l'accueil ne montrait pas. Une app d'avant ne le dit pas, et reçoit encore celle de chaque compte.

## Options écartées

- **L'assistant (IA).** Il coûte, il se règle, et enverrait l'historique dehors chaque jour sans que
  personne l'ait demandé.
- **Les recommandations de TMDB.** Elles proposent surtout des titres que le serveur n'a pas, et ne
  connaissent qu'un titre à la fois, pas une personne.
- **Ce que regardent les autres comptes du serveur.** Trop peu de monde pour que ce soit juste, et cela
  laisserait deviner ce que chacun regarde.
- **Choisir dans l'app.** Deux appareils proposeraient des titres différents, et la notification d'autres
  encore.

## Conséquences

- `GET /api/tonight` rend `ideas`, et garde `idea` (le premier film) pour une app d'avant, qui n'en montre
  qu'une et la lance comme un film.
- Après la mise à jour, les fiches se complètent en tâche de fond, quelques titres par seconde. D'ici là,
  le choix se fait sur les genres. Sans clé TMDB, il en reste là.
- Un titre que TMDB n'a pas identifié ne sort que faute de mieux.
- Sans historique, les titres les mieux notés passent devant, sans raison affichée.
- Les poids sont des constantes, choisies et non apprises : un compte n'a pas assez d'historique pour les
  apprendre, et on sait dire pourquoi une idée est sortie.
