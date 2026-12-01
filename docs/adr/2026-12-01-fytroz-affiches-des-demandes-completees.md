# Les affiches manquantes des demandes se complètent depuis TMDB

- **Statut :** accepté. Vérifié par les tests Go et par `scripts/verify-posters.ts` de MediaHub ;
  **pas encore vu contre un vrai MediaHub ni sur un appareil**.
- **Date :** 2026-12-01
- **Portée :** `server/mediahub/posters.go`, `lots.go`, `requests.go`,
  `server/handlers/request_posters.go`, `app/lib/models/tmdb_image_url.dart`. Côté MediaHub :
  `lib/services/poster-filler.ts`, `request-posters.ts`, `media-requests.ts`. Prolonge
  l'[ADR-0089](0089-mediahub-compagnon-de-demandes.md).

## Contexte

« Toutes les demandes » montrait des suites de cartes sans affiche, sur tous les appareils. Une
demande faite depuis l'interface web de MediaHub n'envoie que l'identifiant, le type et le titre :
MediaHub lisait bien l'affiche chez TMDB, mais seulement pour sa notification, et enregistrait celle
du corps de la requête, absente. L'import de Jellyseerr n'en écrivait jamais. La page web de MediaHub
la retrouvait à chaque affichage sans l'enregistrer, ce qui cachait le défaut à qui ne regarde pas Onyx.

## Décision

1. **MediaHub enregistre l'affiche de TMDB avec la demande**, et complète à la lecture les demandes
   déjà là : l'affiche trouvée s'écrit dans toutes les lignes du titre, sans migration et sans changer
   `updatedAt` (Onyx y lit l'heure d'arrivée).
2. **Le serveur Onyx complète aussi**, en mémoire, pour les compagnons qu'on ne met pas à jour
   (un MediaHub plus ancien, OnyxHub, Seerr). Il réutilise la fiche de la recherche
   (`cachedTMDBTitleRow`, un jour) et n'écrit rien chez le compagnon.
3. **Compléter ne fait jamais attendre.** La liste est relue toutes les cinq secondes : une lecture
   rend ce qui est su et met le reste en file, trois appels à la fois, un par titre. Une affiche
   trouvée se garde une semaine, un titre sans affiche ou en échec attend une heure.
4. **Une affiche est un chemin TMDB ou l'adresse complète d'un autre hôte.** Une adresse TMDB
   complète se ramène à son chemin, un chemin de Radarr ou Sonarr (`/MediaCover/…`) vaut absente.

## Alternatives écartées

- **Compléter dans l'app.** Chaque appareil relirait TMDB, et une app plus ancienne resterait sans
  affiches.
- **Compléter dans Onyx seulement.** Les notifications de MediaHub et les évènements envoyés à Onyx
  en manqueraient encore, et la mémoire d'Onyx se vide à chaque redémarrage.
- **Attendre TMDB dans la réponse.** Trente titres à relire feraient une liste de plusieurs secondes
  la première fois, et une liste figée quand TMDB ne répond pas.

## Conséquences

- La première lecture d'une demande sans affiche peut encore la rendre vide ; la suivante l'a. Une
  liste où plus rien n'avance n'est pas resondée : l'affiche y arrive à l'ouverture suivante.
- Une demande relayée par Onyx à un MediaHub ancien peut encore s'y enregistrer sans affiche : Onyx
  la complète à chaque lecture.
