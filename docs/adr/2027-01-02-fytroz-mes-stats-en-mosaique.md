# « Mes stats » : des cartes qui remplissent la page et se filtrent entre elles

- **Statut :** accepté
- **Date :** 2027-01-02
- **Portée :**
  - Serveur : `handlers/stats_personal_sessions.go`, `handlers/stats_personal.go`, `handlers/stats_personal_titles.go`, `handlers/stats.go`, `contract/my_stats.json`, `server/README.md`.
  - App : `models/play_sessions.dart`, `models/personal_stats.dart`, `screens/settings/my_stats/`, `screens/settings/pages/my_stats_page.dart`, `screens/settings/widgets/my_stats/my_stats_summary.dart`, `screens/settings/widgets/settings_page.dart`, `screens/settings/widgets/settings_segmented.dart`, `theme/app_colors.dart`, `theme/app_motion.dart`.
- **Complète l'ADR [2026-11-26-tsuky-statistiques-personnelles](2026-11-26-tsuky-statistiques-personnelles.md)** : l'entrée, la route et les chiffres restent ; la page et son point 3 changent.

## Contexte

1. Les colonnes de la page finissaient à des hauteurs différentes, et rien n'y réagissait : pour savoir ce qu'on avait regardé un mardi soir, il n'y avait pas de réponse.
2. Le serveur n'envoyait que des sommes déjà faites (par jour, par genre, par appareil). Croiser deux axes demandait un appel par combinaison, ou le détail des lectures.

## Décision

1. **`GET /api/me/stats` gagne `personal.sessions`** : la liste des titres, celle des appareils, et chaque lecture qui les désigne par leur rang, à l'heure de l'appareil. Elle remonte une période plus tôt, pour comparer, sauf avec `all=1`. Elle ne concerne que le compte appelant et n'existe pas côté administration.
2. **L'app calcule tout ce que la page montre**, en un passage sur ces lectures (`stats_tally.dart`). Les axes se cumulent, les valeurs d'un axe s'ajoutent. Un graphique n'est pas filtré par son propre axe : sans cela, on ne pourrait pas y choisir une seconde valeur.
3. **Un titre a une couleur, la même partout** : barres, horloge, semaine, mosaïque (qui sert de légende). Huit couleurs fixes, attribuées au temps regardé sur la période ; les suivants sont gris, et au-delà de dix ils se partagent « Autres titres ». Un filtre ne redistribue pas les couleurs.
4. **Les cartes remplissent la page** : une grille de douze colonnes dont les rangées se partagent la hauteur (`fitRows`). Sous un minimum lisible, la page défile. Trois rangées sur un grand écran, deux sur une petite fenêtre et un téléviseur (les records deviennent un onglet), quatre sur une tablette, une colonne sur un téléphone.
5. **Un serveur qui n'envoie pas `sessions` garde l'ancienne page** (`MyStatsSummary`), sans filtres.

## Conséquences

- Les séances pèsent environ 100 octets chacune avant compression : quelques centaines de ko pour plusieurs années. C'est le prix d'une page qui répond sans appel réseau.
- Sur un téléviseur, l'horloge et la grille de la semaine ne se visent pas heure par heure : les quatre moments de la journée, à côté, prennent le focus.
- Un texte agrandi augmente les minimums des rangées : la page défile plutôt que de couper.
- Épinglé par `stats_personal_sessions_test.go`, `TestAPIContract`, `my_stats_engine_test.dart` (filtres, couleurs, records, mise en place), `my_stats_board_test.dart` (alignement en bas, débordements, filtres, télécommande), `my_stats_page_test.dart` (serveur ancien).
