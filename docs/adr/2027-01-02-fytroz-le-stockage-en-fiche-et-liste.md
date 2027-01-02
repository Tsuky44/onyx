# Le stockage en fiche et liste

- **Statut :** accepté
- **Date :** 2027-01-02
- **Portée :** `app/lib/screens/settings/pages/storage_page.dart`, `app/lib/screens/settings/storage/`, `app/lib/models/storage_admin.dart`, `server/handlers/admin_storage.go`, `server/handlers/admin_storage_facts.go`
- **Contredit en partie :** 2026-12-01-fytroz-le-stockage-fonctionne-comme-celui-de-mediahub (volet à droite, trois tris, mêmes filtres que MediaHub)

## Contexte

La page reprenait celle de MediaHub : un tableau, et un volet qui glissait à droite au toucher d'un titre. Le volet resserrait la liste à chaque ouverture, les poids du haut partaient au défilement, et rien ne répondait à la question qu'on vient y poser : que puis-je supprimer, et combien j'y gagne ? Ni la place qui reste sur le disque, ni les titres que leurs demandeurs ont déjà vus n'étaient connus. Sur un téléphone, la même liste avec ses cases, ses quatre puces et ses trois lignes par titre ne montrait que quatre films.

## Décision

**Trois présentations d'un même état** (`StorageBrowser`), choisies par `StoragePage` :

- `StorageDesk`, à partir de 940 × 480 (× la taille du texte) à côté de la barre des réglages : la fiche à gauche, la liste à droite. Seuls les deux volets défilent et ils finissent au même niveau. Une fiche est toujours ouverte ; après une suppression, c'est celle du voisin.
- `StoragePhone`, sous 600 px hors téléviseur : toucher ouvre la fiche en écran, l'appui long coche, toucher coche ensuite, Retour décoche. Le bouton de suppression est en bas.
- `StorageListView`, la liste en une colonne, pour un téléviseur, une tablette et une petite fenêtre. Elle n'a pas changé, sauf qu'un titre s'y ouvre toujours en écran.

`StorageDock` et `StorageScrollAnchor` disparaissent : plus rien ne s'ouvre en poussant la liste.

**Le disque est l'onglet.** Séries, films et place libre se partagent une barre selon leur poids ; les deux premiers se choisissent en les touchant.

**Quatre tris tout faits**, chacun avec son poids : tout, jamais regardés, oubliés depuis 6 mois, vus par qui les a demandés. Ce ne sont que des réglages de `StorageFilters` : ils se cumulent avec « Ajouté », « Taille » et la recherche, et le poids affiché en tient compte. « Regardé » au mois près reste dans la liste en une colonne, « Demandé » aussi et dans la feuille du téléphone ; posés là, ils se retirent partout.

**La fiche** est la même partout. Elle dit le poids du titre face à la moyenne de son type, ses saisons, qui le regarde, qui l'a demandé et où il est rangé. Le résumé, les genres et la note sont partis : ils sont sur la fiche du catalogue, qu'un bouton ouvre par-dessus.

**Le serveur** ajoute à la liste l'année, la durée, le nombre de saisons, `seen_by_requesters` (tous les demandeurs ont fini le titre) et `space` (les disques des bibliothèques de films et de séries, chacun compté une fois).

## Conséquences

- Devant un serveur d'avant, l'app ne montre ni place libre, ni « Vus par qui les a demandés », ni sous-titre de film.
- `seen_by_requesters` est faux au moindre doute : pas de demande, demandeur sans compte ici, série non finie.
- La place après suppression est une estimation : deux titres peuvent partager un fichier (liens physiques). La relecture qui suit donne la vraie.
- Sur un ordinateur, une ligne n'a plus de corbeille : on supprime de la fiche ou de la sélection.
- Un premier appui sur « Taille » retourne l'ordre au lieu de choisir celui qu'on voit déjà (`turnSort`) ; la liste en une colonne garde les trois temps de MediaHub.
