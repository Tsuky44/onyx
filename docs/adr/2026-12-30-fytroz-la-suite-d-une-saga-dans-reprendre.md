# La suite d'une saga dans « Reprendre »

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-30. Vérifié par les tests du serveur.
- **Date :** 2026-12-30
- **Portée :** `server/handlers/continue_watching_saga.go` ; dans l'app, `models/media.dart` et
  `widgets/global/continue_watching_card.dart`.
- **Prolonge** l'ADR 2026-12-30-fytroz-la-saga-dans-la-recherche.

## Contexte

Un épisode terminé fait entrer le suivant dans « Reprendre ». Un film terminé en sortait sans rien laisser,
même au milieu d'une saga : il fallait aller chercher la suite soi-même.

## Décision

1. **Le serveur ajoute la suite** à `continue_watching` : le premier film non vu qui suit, dans l'ordre de
   sortie, le dernier film de la saga que le compte a terminé. Elle prend la date de ce film, et donc sa
   place dans la rangée.
2. **Un seul film par saga.** Si un autre de ses films est déjà en cours depuis, c'est lui la suite.
3. **Seulement les films du serveur.** S'il en manque un, le suivant est proposé.
4. **Pendant deux mois** après le dernier film terminé. Sans limite, un compte qui a des années
   d'historique verrait la rangée se remplir de sagas laissées de côté.
5. **La retirer de la rangée la retire pour de bon**, comme un film en cours. Le film d'après ne prend pas sa
   place.
6. **La carte dit pourquoi le film est là** : « Suite de la saga » (`next_in_saga`). Une ancienne app
   montre le film sans cette mention.

## Conséquences

- Marquer un film comme vu à la main fait aussi venir la suite.
- La saga d'un film est lue en tâche de fond (`title_traits`) : un film tout juste ajouté peut attendre un peu.
