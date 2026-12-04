# Deux séries homonymes restent deux séries

- **Statut :** accepté
- **Date :** 2026-12-04
- **Portée :** indexeur (`server/indexer/show_homonyms.go`, `show_resolve.go`, `relink.go`). Le rendu côté application n'est pas modifié.

## Contexte

Une bibliothèque contenant `One Piece (1999)` (l'anime) et `ONE PIECE (2023) (2023)` (la série live)
affichait une seule fiche « ONE PIECE » 2023 de treize saisons, avec les épisodes des deux œuvres.
Le titre affiché des deux dossiers est le même une fois l'année retirée, et trois endroits
rapprochaient les séries sur ce seul titre :

1. `findOrCreateShow` : quand la fiche TMDB du dossier n'était pas encore en base, la recherche par
   titre rattachait le dossier à la première série de même nom, quelle que soit sa fiche TMDB.
2. `dedupeDuplicateShows` : la dernière passe fusionnait toutes les séries de même titre, même
   identifiées sur deux fiches TMDB différentes.
3. `RelinkEpisodesToShows` : le cache par titre envoyait les épisodes des deux dossiers vers la série
   résolue pour le premier.

## Décision

Le titre ne rattache un dossier à une série existante que si rien ne les distingue
(`sameShowIdentity`) :

- deux fiches TMDB connues et différentes désignent deux œuvres ;
- deux années connues à plus d'un an d'écart aussi (même tolérance que l'appariement TMDB,
  ADR-0002). L'année vient de la fiche TMDB retenue, sinon du nom du dossier.

Une information absente d'un côté ne départage rien : le comportement d'avant est conservé.

La passe de dédoublonnage par titre ignore un groupe qui porte plus d'une fiche TMDB. Le
re-rattachement met en cache la série par dossier, comme le scan, et non plus par titre.

## Conséquences

- Les bibliothèques déjà fusionnées se réparent par « Réidentifier tout le catalogue » : le
  re-rattachement crée la série manquante et y déplace les épisodes en gardant leur `id`
  (progression et sous-titres préservés), puis chaque série est ré-identifiée depuis son dossier.
- Une série non identifiée sur TMDB et sans année dans son dossier peut encore rejoindre une
  homonyme identifiée : rien ne permet de les distinguer.
