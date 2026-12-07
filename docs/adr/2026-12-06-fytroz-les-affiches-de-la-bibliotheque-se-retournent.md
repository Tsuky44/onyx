# Les affiches de la bibliothèque se retournent comme « Reprendre »

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-06 (« dans les bibliothèques je veux
  qu'on puisse ouvrir ce menu comme sur Reprendre, avec des petites options, notamment ajouter à
  une liste, et la même animation »), sur maquettes validées. Vérifié par les tests de l'app et
  par des captures rendues (bureau, téléphone, série) ; **pas encore vu sur un appareil**.
- **Date :** 2026-12-06
- **Portée :** `app/lib/widgets/global/media_poster_menu.dart` (nouveau),
  `app/lib/widgets/global/poster_card.dart`, `app/lib/widgets/global/media_card.dart`,
  `app/lib/widgets/global/poster_flip/`, `app/lib/providers/library_provider.dart`.
- **Complète** l'ADR-0070 (listes de lecture) et l'ADR-0132 (menu « Plus » des fiches).

## Contexte

Seule une carte « Reprendre » de l'accueil avait un menu : son affiche se retourne et porte ses
actions au dos. Dans une bibliothèque, ranger un film dans une liste ou le marquer vu demandait
d'ouvrir sa fiche.

## Décision

1. **Le même retournement.** `PosterCard.onMenu` ouvre le menu au clic droit, à l'appui long, à
   la touche menu de la télécommande (et OK tenu), et par un « ⋯ » au survol d'une souris, posé à
   gauche : la pastille « vu » tient le coin droit. Pas de « ⋯ » au doigt, qui a l'appui long.
   `MediaCard` le branche pour un film ou une série, partout où elle sert (bibliothèques, rangées
   de l'accueil, recherche du bureau).
2. **Les actions** (`MediaPosterMenu`) : Lecture ou « Reprendre », « Aller à l'affiche »,
   « Ajouter à une liste » (la feuille existante), « Marquer comme vu / non vu », et pour un film
   hors téléviseur la ligne de téléchargement de sa fiche. Les actions d'administration restent
   sur la fiche.
3. **Le dos suit le serveur.** `showPosterFlipMenu` accepte un `ValueListenable<PosterFlipContent>` :
   l'affiche se retourne tout de suite avec ce que la grille sait, puis le dos écrit l'épisode à
   reprendre d'une série (`/api/shows/:id/resume`) et « Dans vos listes » quand le titre y est
   déjà. Sans réponse, le dos reste comme à l'ouverture.
4. **Une série se marque en entier.** `LibraryProvider.setShowWatched` relit les saisons et leurs
   épisodes, puis envoie ceux que le serveur possède en un seul lot (`setMediasWatched`). Aucune
   route nouvelle.
5. **Un dos jamais plus petit que celui de « Reprendre »** (176 × 1,18 de large) : l'affiche d'une
   grille de téléphone fait 110 de large, son dos agrandi de 18 % ne logeait pas les actions.

## Conséquences

- Marquer une série vue coûte une requête par saison avant le lot : acceptable pour un geste rare.
- Le signet « Dans vos listes » arrive une fraction de seconde après l'ouverture du dos.
- Une action de plus au dos se déclare dans `MediaPosterMenu`, pas dans la carte.
