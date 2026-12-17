# L'heure qu'il est, au bout de l'en-tête de l'app

- **Statut :** accepté. Demandé par l'utilisateur (2026-12-17), qui a choisi l'emplacement sur
  trois maquettes : « entre l'icône de profil et les boutons de fenêtre ».
- **Date :** 2026-12-17
- **Portée :** `screens/shell/shell_header_clock.dart`, `shell_desktop_header.dart`,
  `shell_tv_header.dart`, `widgets/global/minute_clock.dart`, `onyx_chrome_clock.dart`,
  `test/shell_header_clock_test.dart`.

## Contexte

Le lecteur donne l'heure (`2026-12-16-tsuky-l-heure-au-centre-du-lecteur.md`). Le reste de l'app
non, alors qu'en plein écran sur un ordinateur et sur un téléviseur rien d'autre ne l'affiche.

## Décision

1. **L'heure suit le compte**, après un trait : avant les boutons de la fenêtre sous Windows, au
   bout de la rangée sur le Mac, le web et un téléviseur.
2. **Pas sur téléphone ni tablette** : leur barre d'état la donne déjà. Sur un ordinateur, elle
   s'efface sous 1050 points de large, pour laisser la place aux onglets.
3. **Une seule horloge** : `MinuteClock` porte le minuteur calé sur la minute et le dessin de
   l'écran de pause. Le lecteur et l'en-tête n'en choisissent que la taille.
4. **Elle laisse passer le pointeur** : sous elle, l'en-tête déplace la fenêtre.
5. **Elle porte des deux-points**, gris comme les minutes, remontés au milieu des chiffres. Sans
   eux, l'utilisateur ne la lisait pas comme une heure (« 1101 » se lit comme un nombre) ; choisis
   sur maquettes le 2026-12-17 contre « 11 h 01 » (à traduire) et une icône d'horloge (plus
   chargé). Le dessin étant partagé, le lecteur et l'écran de pause les gagnent aussi. Contredit
   `2026-12-01-fytroz-pause-l-heure-decoupee-dans-l-image.md` (seconde moitié, point 7) et
   `2026-12-16-tsuky-l-heure-au-centre-du-lecteur.md` (point 1) sur « sans deux-points », et là
   seulement.

## Écarté

- **À côté du logo** : elle poussait les onglets, dont le nombre n'est pas borné.
- **En grand sur la bannière de l'accueil** : une seule page, et elle partait au défilement.

## Conséquences

- Aucune nouvelle chaîne : `Il est {0}` (lecteur d'écran) a déjà ses traductions FR/EN.
- Rien côté serveur ni contrat d'API.
