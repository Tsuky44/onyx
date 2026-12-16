# Une série prise épisode par épisode tient en un seul bloc dépliable

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-15 (« que ce soit en une notif et
  que l'on puisse la dérouler pour voir où en est chaque épisode »). `flutter analyze` propre sur
  les fichiers touchés, `test/request_transfer_test.dart` et
  `test/request_episode_group_tv_test.dart` passent. Pas encore vu sur un appareil ni contre un
  vrai MediaHub.
- **Date :** 2026-12-15
- **Portée :** `app/lib/screens/requests/widgets/request_progress_panel.dart`,
  `request_episode_group.dart` (nouveau), `request_journey_card.dart` (nouveau, la carte d'une
  release sortie du panneau), `app/lib/l10n/en.dart`.
- **Amende** l'[ADR du suivi par release](2026-11-30-fytroz-le-suivi-par-release-et-le-parcours-a-quatre-etapes.md),
  point 4 : la fiche ne montre plus une carte par release quand les releases sont des épisodes.
  Rien ne change chez MediaHub ni dans le serveur d'Onyx.

## Contexte

Quand sorraa ne trouve pas de pack de saison, il prend une release par épisode. La fiche d'une
demande dessinait une carte par release : la première passait du téléchargement à l'import,
puis les autres arrivaient l'une après l'autre, chacune avec son parcours à quatre étapes, et
poussaient la fiche vers le bas (huit cartes, puis « + 12 autres releases en route »). On ne
voyait plus d'un coup d'œil où en était la saison.

## Décision

1. **Dès deux releases d'un épisode chacune** (`RequestProgressPanel.groupFrom`), en route ou
   arrivées, elles tiennent dans un seul bloc (`RequestEpisodeGroup`). Une release seule, un film
   ou un pack de saison gardent leur carte. Le bloc compte pour une carte dans
   `RequestProgressPanel.maxShown`.
2. **Replié** (par défaut) : « Saison 2 · 10 épisodes » (le seul compte sur plusieurs saisons),
   « 3 sur 10 arrivés », un segment par épisode et une ligne qui compte les épisodes par étape
   (« 5 en téléchargement • 2 en import • 3 arrivés • 1 en échec »). Le segment se remplit sur la
   première moitié pendant le téléchargement, sur la seconde pendant l'import : c'est un dessin,
   pas une mesure, et il ne sert qu'à ce résumé.
3. **Déplié** : une ligne par épisode, rangée par saison puis par épisode, avec son étape (les
   mots de `RequestTransferWords`, les mêmes que sur la carte), une barre de l'étape en cours, ses
   chiffres, le fichier en copie ou la raison d'un échec, et le bouton « Relancer l'import » pour
   qui règle le serveur. Une ligne arrivée dit quand et le temps mis.
4. **Le dépliage survit au sondage** : le bloc porte une clé stable, la relecture toutes les deux
   à cinq secondes ne le referme pas.
5. **À la télécommande**, l'en-tête est une seule cible (`RequestTvTarget`), OK le déplie.

## Écarté

- **Faire regrouper par MediaHub.** Il rend déjà chaque release avec sa saison et son épisode :
  le regroupement est une affaire d'affichage, la règle des étapes reste chez lui.
- **Reprendre le parcours à quatre étapes dans l'en-tête du bloc.** Il faudrait choisir une étape
  pour toute la saison, ce que fait `summariseTransfers` chez MediaHub pour « Mes demandes » :
  recalculer cette règle dans l'app est écarté par l'ADR du suivi par release. Les segments
  montrent chaque épisode sans rien résumer.
- **Une carte complète par épisode une fois déplié.** Vingt parcours à quatre étapes l'un sous
  l'autre : on retombait sur la liste qu'on voulait éviter.

## Conséquences

- Les notifications système et la cloche ne changent pas : la cloche annonce toujours le titre
  devenu disponible, une fois.
- Tant qu'un seul épisode est pris, il a sa carte ; le bloc apparaît au deuxième.
- Tests : `request_transfer_test.dart` (bloc replié et déplié, ordre des épisodes, dépliage gardé
  au sondage, téléphone, relance depuis un épisode), `request_episode_group_tv_test.dart` (OK
  déplie, une seule cible).
