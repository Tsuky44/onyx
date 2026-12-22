# Sur Tizen, ni arbre d'accessibilité, ni onglets d'avance, ni console

- Date : 2026-12-22
- Auteur : tsuky
- Fichiers : `app/lib/screens/auth/login_screen.dart`,
  `app/lib/screens/shell/main_shell.dart`, `app/web/tizen_console.js`,
  `app/lib/tv/nav/tv_rail_start.dart`, `app/lib/tv/tv_focus.dart`

## Contexte

Sur un téléviseur Samsung de 2024, l'app n'était pas fluide, la navigation se
trompait, et du texte technique s'affichait par moments par-dessus.

Mesuré dans un Edge bridé (processeur ÷ 4, rendu logiciel, 1920 × 1080,
identité Tizen 8), le même parcours de 18 touches sur l'accueil :

| | Avant | Après |
|---|---|---|
| Juste après la connexion | 12 images/s, p95 251 ms | 28 images/s, p95 83 ms |
| Après une relance | 26 images/s, p95 100 ms | 39 images/s, p95 67 ms |
| Fin des blocages au lancement | 7,2 s | 5,7 s |

- L'écran de connexion allume l'arbre d'accessibilité du web, pour les
  gestionnaires de mots de passe. Le moteur ne l'éteint plus ensuite : toute
  l'app se doublait en HTML à chaque image.
- Trois secondes après l'accueil, tous les onglets se montaient d'un coup.
- Une trace de débogage partait à chaque touche, en release aussi.

## Décision

- L'arbre d'accessibilité ne s'allume pas sur un téléviseur (LG et Samsung), qui
  n'a pas de gestionnaire de mots de passe.
- En mode léger (toujours actif sur Tizen), un onglet se monte quand on
  l'ouvre.
- Sur Tizen, la console du navigateur est muette et les erreurs non rattrapées
  n'y vont plus. `localStorage.onyx_console = '1'` la rétablit. Le journal de
  Paramètres garde tout.

Navigation, pour tous les téléviseurs :

- une rangée défilée s'entre bien par sa première carte (ADR-0113) : la deuxième
  ou la troisième passaient pour elle ;
- le retour au début d'une rangée ne reprend plus une flèche déjà pressée ;
- Haut depuis le contenu arrive sur l'onglet affiché, la recherche comprise dans
  la règle depuis qu'elle est à gauche d'Accueil.

## Conséquences

- La première ouverture d'un onglet se paie à ce moment-là, sur tout appareil en
  mode léger.
- L'origine du texte technique est une déduction : Onyx n'en dessine aucun, il
  ne pouvait venir que de la console. À confirmer sur un vrai téléviseur.
- Les mesures ne viennent pas d'un téléviseur. Si l'app y manque encore de
  fluidité, la piste suivante est de dessiner en 1280 × 720 : occupation de 73 %
  à 61 % sur le même banc, mais des textes moins nets.
- `test/tizen_fluidity_guard_test.dart` tient ces règles.
