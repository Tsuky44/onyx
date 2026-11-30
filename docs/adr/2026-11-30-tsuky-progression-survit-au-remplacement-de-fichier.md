# La progression survit au remplacement d'un fichier

- **Statut :** accepté
- **Date :** 2026-11-30
- **Portée :**
  - Serveur : `indexer/progress_carryover.go` (nouveau), `indexer/indexer.go` (suppression d'un fichier disparu, insertion d'un film ou d'un épisode), migration 36 `progress_carryover`, `handlers/media_details.go` (fiche d'une saison ou d'un épisode).
  - App : `screens/player/player_media_info.dart`, `screens/player/player_screen_startup.dart`.

## Contexte

1. Un épisode tout juste sorti est souvent remplacé dans les heures ou les jours qui suivent : REPACK, PROPER, meilleure qualité trouvée par Sonarr/Radarr, renommage. Le fichier change de chemin.
2. L'indexeur reconnaît un fichier par son chemin. Le remplaçant reçoit une ligne `medias` neuve (nouvel id) et l'ancienne ligne est supprimée quand son fichier manque ; `progressions` part avec elle (`ON DELETE CASCADE`).
3. Symptôme : un épisode « Nouveau » dans « À reprendre », regardé, marqué vu… puis, « au bout d'un moment », de nouveau non vu et de nouveau « Nouveau » (la nouvelle ligne a un `created_at` frais).
4. L'ordre des événements n'est pas fiable : Sonarr supprime l'ancien fichier avant de déplacer ou copier le nouveau, une copie entre disques dure des minutes, et la surveillance traite la suppression seule. Réutiliser la ligne au moment de l'insertion ne suffit donc pas : elle peut déjà être supprimée.
5. Côté lecteur, un épisode ouvert depuis la liste d'une saison ne connaît que son parent, la saison. La fiche (`GET /api/media/:id/details`) n'acceptait que les films et les séries : 404, pas de logo, et le bandeau du haut prenait le titre de l'épisode comme nom de série.

## Décision

1. **Identité de remplacement.** Un épisode se reconnaît à sa série (TMDB, sinon son titre en minuscules) et à ses numéros de saison et d'épisode ; un film à son identifiant TMDB. Un film non identifié ou un épisode sans numéro n'a pas d'identité : on ne devine pas.
2. **Au moment de supprimer une ligne dont le fichier a disparu**, sa progression :
   - passe directement sur une autre ligne de même identité dont le fichier existe (le nouveau fichier est arrivé avant que l'ancien ne parte) ;
   - sinon est mise de côté dans `progress_carryover (identity, user_id, …, removed_at)`.
3. **À l'insertion d'un film ou d'un épisode**, la ligne reprend la progression mise de côté sous son identité, puis l'entrée est effacée.
4. Dans les deux cas, **la plus récente gagne** (`updated_at`), comme pour une lecture rejouée hors ligne.
5. Une progression mise de côté expire au bout de **30 jours** : le média a alors été retiré pour de bon.
6. La suppression volontaire d'un média (`media_delete.go`) et l'oubli d'une bibliothèque ne mettent rien de côté.
7. **La fiche d'une saison ou d'un épisode est celle de sa série.** Le serveur remonte au parent ; l'app apprend le nom de la série de cette fiche et n'affiche plus jamais le titre de l'épisode à sa place (vide en attendant).

## Conséquences

- Un épisode ou un film remplacé garde son état « vu » et sa position, quel que soit l'ordre dans lequel l'ancien fichier part et le nouveau arrive.
- L'id du média change quand même : les sous-titres extraits, les marqueurs de générique et l'historique restent attachés à l'ancienne ligne et sont recalculés pour la nouvelle. Garder l'id demanderait de suivre un fichier à travers un déplacement, ce que le disque ne dit pas.
- Les lignes `progress_carryover` n'ont pas de clé vers `medias` (la ligne n'existe plus) ; la purge est faite à chaque mise de côté.
- Un ancien serveur répond toujours 404 à la fiche d'une saison : l'app y montre un bandeau vide plutôt que le titre de l'épisode.
