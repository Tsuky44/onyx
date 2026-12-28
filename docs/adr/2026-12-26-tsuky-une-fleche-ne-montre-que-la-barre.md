# Une flèche ne montre que la barre de lecture, et dit de combien on a avancé

- **Statut :** accepté. Demandé par l'utilisateur (2026-12-26), sur le modèle de YouTube. Couvert
  par des tests ; **pas encore vu sur un téléviseur ni sur un ordinateur**.
- **Date :** 2026-12-26
- **Portée :** `screens/player/hooks/use_key_seek.dart`, `player_screen_flow.dart` (`_seekByKey`),
  `player_screen_remote.dart`, `player_screen_chrome.dart` (`_showControlsTransient`),
  `player_key_routing.dart`, `widgets/onyx/`, `test/key_seek_test.dart`.

## Contexte

Une flèche levait le chrome entier (logo, boutons, onglets) par-dessus l'image, et rien ne disait
de combien des appuis répétés avaient déplacé la lecture. En lecture directe, le moteur ne rapporte
sa position qu'une fois la recherche faite : des appuis rapides pouvaient partir de la même seconde.

## Décision

1. **Gauche et droite (et J, L) ne lèvent que la barre et ses temps**, au clavier comme à la
   télécommande. Chaque élément garde sa place : rien ne saute quand le reste arrive.
2. **Un chrome déjà entier le reste.** Rien ne disparaît sous une flèche.
3. **Une bulle sur la position donne le cumul** (« +30 s », puis « +01:30 »). Au clavier, une pastille
   arrondie seule, sans vignette ni temps d'arrivée (demande de l'utilisateur, 2026-12-27) : l'image
   du film suit déjà. Sur un téléviseur, où la recherche attend la fin des appuis, la vignette
   reste. La bulle part après 1,2 s sans appui ; changer de sens recompte depuis zéro.
4. **Chaque pas part de la cible du précédent**, pas de la position rapportée par le moteur.
5. **Au clavier, le premier appui part tout de suite ; les suivants, à moins de 250 ms, ne font
   qu'une recherche**, vers la dernière cible. Une touche maintenue en demandait une trentaine par
   seconde. La barre et la bulle suivent chaque appui, et gardent la cible jusqu'à 3 s de plus si
   le moteur tarde à la rejoindre.
6. **La barre seule part au bout de 2 s** au lieu de 4. Une souris qui bouge, OK, haut ou bas font
   venir le chrome entier. Complète l'ADR-0006 : la télécommande reste posée sur la barre.

## Écarté

- **Différer aussi le premier appui, comme `RemoteSeek`** : l'image ne répondait qu'après 650 ms.
- **Le glissé du trackpad de l'Apple TV dans le cumul** : le doigt ne compte pas des appuis ; il a
  la barre seule et la vignette.

## Conséquences

- Aucune nouvelle chaîne : `{0} s` a déjà ses traductions FR/EN.
- Rien côté serveur ni contrat d'API.
