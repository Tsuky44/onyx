# Le parcours d'une saga

- **Statut :** accepté, maquette « C · Parcours » choisie par l'utilisateur le 2026-12-30. Les tests de l'app
  sont écrits mais n'ont pas tourné sur le poste où ils l'ont été (Flutter absent).
- **Date :** 2026-12-30
- **Portée :** `app/lib/screens/library/collection_screen.dart`, `saga_journey.dart` et ses widgets
  `saga_step_marker.dart`, `saga_progress_bar.dart`, `saga_resume_button.dart`, `saga_groups_sliver.dart`.
- **Prolonge** les ADR 2026-12-30-fytroz-la-saga-dans-la-recherche et
  2026-12-30-fytroz-la-suite-d-une-saga-dans-reprendre.

## Contexte

La page d'une saga ne disait pas quels films étaient vus. L'utilisateur veut que ce soit bien plus visible que
la petite pastille de l'accueil et de la bibliothèque.

## Décision

1. **Une étape au-dessus de chaque affiche** : un numéro, relié à ses voisins par une ligne. Une fois le film
   vu, l'étape devient une grosse coche verte, la ligne verdit et l'affiche s'éteint.
2. **Le film où l'on en est** est bleu, avec un contour : « En cours », ou « À suivre » s'il n'est pas commencé.
   Une saga jamais commencée ne met aucun film en avant.
3. **En haut de la page**, l'avancement (« 3 films vus sur 8 ») et un bouton qui lance ce film.
4. **Le serveur décide de ce film** quand la rangée « Reprendre » en porte un de la saga. Sinon, l'app prend le
   film commencé, puis celui qui suit le dernier vu.
5. **Les ajouts de l'assistant n'ont pas d'étapes**, car ils n'ont pas d'ordre. Un titre vu y porte la même
   coche, sur son affiche éteinte.
6. **Un film en plusieurs copies est vu dès que l'une l'est**, et se retrouve par son identifiant TMDB : la saga
   et la bibliothèque peuvent en nommer deux copies différentes, et il passait alors pour non vu.

## Conséquences

- La pastille « vu » des autres grilles ne change pas : sur quarante affiches, ce vert prendrait le dessus.
- Un film absent garde ses couleurs sous un voile et sa pastille « Indispo » : il ne se confond pas avec un film vu.
