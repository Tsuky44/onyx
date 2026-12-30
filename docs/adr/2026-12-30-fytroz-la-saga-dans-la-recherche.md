# La saga dans la recherche, et l'assistant autour d'elle

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-30. Vérifié par les tests du serveur ; ceux
  de l'app sont écrits mais n'ont pas tourné sur le poste où ils l'ont été (Flutter absent).
- **Date :** 2026-12-30
- **Portée :** `server/handlers/collections.go`, `server/handlers/collection_extras.go`,
  `server/indexer/collections.go`, `server/listassistant/saga.go`, migration 57 ; dans l'app,
  `services/collection_search.dart`, `services/api/collections.dart`, `screens/search/`,
  `widgets/global/tv_poster_wall.dart`, `screens/library/collection_screen.dart` et `saga_assistant.dart`.

## Contexte

Chercher « Harry Potter » rendait les films un par un. La page de la saga existait, mais il fallait passer
par la fiche d'un de ses films pour l'ouvrir, et ses films y étaient dans l'ordre de TMDB, pas dans celui
de leur sortie. L'utilisateur veut la saga en haut de la recherche, ses films dans l'ordre, et que
l'assistant du serveur puisse y ajouter des titres, dans l'esprit des listes.

## Décision

1. **Le serveur trouve les sagas** (`GET /api/collections?query=`). Il passe d'abord par ses films :
   la saga d'un film est déjà connue de l'indexeur (`title_traits`). Il y ajoute celles que TMDB trouve par
   leur nom et dont il a un film. Trois au plus.
2. **Sans saga sur le serveur**, un compte qui peut demander des titres reçoit la première saga de TMDB qui
   porte ce nom. Les autres comptes ne voient rien : ils n'en feraient rien.
3. **Une carte au-dessus des résultats** sur ordinateur et téléphone, un premier rayon d'affiches sur
   téléviseur et Apple TV. La requête part à la pause dans la frappe, comme celle du catalogue.
4. **Le serveur trie la saga par date de sortie**, les films sans date à la fin. L'app affiche l'ordre reçu.
5. **L'assistant se demande par un bouton**, jamais tout seul : chaque demande compte dans la limite du jour
   du compte. Il ne propose que des titres que TMDB confirme, rangés par catégories.
6. **Sa réponse est gardée pour tout le serveur**, par langue. Une saga est la même pour tous : la redemander
   par compte dépenserait des demandes pour le même résultat. Un compte enfant n'en voit que ce que sa
   limite d'âge permet.
7. **Les films de la saga ne changent jamais.** Les ajouts sont des catégories à part, en dessous, avec
   l'en-tête repliable des listes. Sans ajout, la page reste une seule grille.

## Conséquences

- Un ancien serveur n'annonce pas la capacité `collections` : la recherche et la page restent comme avant.
- Les ajouts ne se retirent pas un par un : « Compléter à nouveau » les remplace tous.
- Sur ordinateur, les flèches du clavier ne passent pas par la carte de la saga : elle s'ouvre à la souris.
- La saga d'un film tout juste ajouté apparaît quand l'indexeur a lu ses informations.
