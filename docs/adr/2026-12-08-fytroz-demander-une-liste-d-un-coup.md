# Demander d'un coup les titres d'une liste

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-08 (« permettre de demander d'un coup
  tous les films et séries d'une liste, ou seulement ceux qui ne sont pas disponibles »). Vérifié
  par les tests du serveur ; les tests de l'app sont écrits mais n'ont tourné qu'en CI (pas de SDK
  Flutter sur le poste), et **pas encore vu sur un appareil**.
- **Date :** 2026-12-08
- **Portée :** `server/handlers/watch_list_request.go` (nouveau), `server/models/watch_list.go`,
  `server/main.go`, `contract/watch_list_request.json` ; `app/lib/screens/lists/list_request_action.dart`
  (nouveau), `app/lib/models/watch_list_request.dart` (nouveau),
  `app/lib/screens/lists/widgets/list_detail_actions.dart`, `app/lib/services/api/watch_lists.dart`.
- **Complète** l'ADR-0070 (listes de lecture), l'ADR-0089 (MediaHub v1) et l'ADR-0072 (lot de
  disponibilités).

## Contexte

Une liste composée par l'assistant compte vite trente titres, dont la moitié absente du serveur.
Les demander voulait dire ouvrir chaque fiche du catalogue et toucher « Demander ». Le compagnon
(MediaHub, OnyxHub, Overseerr ou Jellyseerr) ne sait recevoir qu'une demande à la fois.

## Décision

1. **Une route, `POST /api/lists/:id/request`, avec `scope` `all` ou `missing`.** L'app fait un
   seul appel ; le serveur trie et parle au compagnon. Pas N appels depuis l'app : un téléphone
   qui se met en veille au milieu laisserait la moitié des demandes partie sans récapitulatif.
2. **Même droit que « Demander » : `request_media`, sur une liste que le compte voit.** Qui ne
   fait que lire une liste partagée peut en demander les titres, comme il le ferait depuis le
   catalogue. Le compagnon juge encore chaque demande au nom du compte (son rôle, ses quotas).
3. **Le tri se fait avant d'envoyer.** Le lot de disponibilités (`AvailabilityBatch`, par cent)
   dit ce qui est déjà là ou déjà en route. `missing` saute ce que le serveur a (`media_id`, comme
   l'onglet « À demander ») et ce que le compagnon dit disponible. Une demande en route n'est pas
   renvoyée, sauf si elle n'est jamais partie chez le gestionnaire (`not_sent`). `all` renvoie
   aussi ce qui est là : le compagnon complète les saisons qui manquent d'une série.
4. **Chaque titre part comme depuis le bouton « Demander »**, par `mediahub.Client.CreateRequest`,
   une série sans liste de saisons : le compagnon la prend entière (sorraa, Seerr `all`). Quatre
   demandes à la fois : chacune fait lire TMDB et écrire le gestionnaire chez le compagnon.
5. **L'issue de chaque titre est tranchée par le serveur** : `requested`, `already_requested`
   (`created:false` de MediaHub, ou `409`), `available`, `failed` avec le message du compagnon.
   Un `403` ou un compagnon muet arrête la suite : elle échouerait pareil.
6. **L'app propose « Demander les titres… » dans le menu de la liste**, puis un choix « Tout
   demander » / « Seulement les non disponibles », et un récapitulatif (X demandés, Y déjà
   disponibles, Z déjà demandés, échecs avec leur raison).

## Conséquences

- La réponse attend la dernière demande : une liste de mille titres peut prendre plusieurs
  minutes. L'app attend cinq minutes et le dit par un bandeau ; quitter l'écran n'annule rien, le
  récapitulatif vient alors en bandeau.
- Pas de file ni de reprise : une panne au milieu laisse partir ce qui est parti, et le
  récapitulatif le dit. Relancer ne renvoie pas ce qui est déjà en route.
- « Mes demandes » ne se relit pas tout de suite après un lot : son compteur d'envois vit dans
  `MediaRequestsProvider`, qu'une autre tâche modifiait en parallèle. Il se relit à l'ouverture.
