# En pause, l'heure se découpe dans l'image et la barre porte les chapitres

- **Statut :** accepté. Maquette « Mix 2 · Horloge + Vous regardez » choisie par l'utilisateur le
  2026-12-01, qui a demandé d'ajouter les chapitres sur la barre du bas. Vérifié par les tests de
  widget et sur des captures rendues par les tests (1280 × 720 et 900 × 560, police Manrope) ;
  **pas encore vu sur un appareil ni sur une vraie image de lecteur**.
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/player/widgets/pause_info_overlay.dart`, `pause_clock_veil.dart`
  (nouveau), `pause_info_content.dart`, `player_screen_pause_info.dart`,
  `widgets/onyx/onyx_chrome_theme.dart`.

## Contexte

L'écran « Vous regardez » d'ADR-0137 posait la fiche sur l'image en pause, sous un voile dense à
gauche. Lisible, mais sans caractère : une fiche de plus par-dessus une image. Les maquettes de
veille du 2026-12-01 ont cherché une image plus forte, et l'utilisateur a retenu celle où l'heure
qu'il est, en très grands chiffres, sert de fenêtre sur l'image.

## Décision

1. **Un voile presque opaque, et l'heure découpée dedans** (`PauseClockVeil`). Le voile
   (`pauseInfoVeil`, noir à 93 %) ne laisse de l'image qu'un fantôme ; les chiffres y sont peints en
   `dstOut` dans un calque, et l'image du lecteur paraît nette à travers eux. Rien n'est chargé :
   c'est l'image en pause elle-même, dessous.
2. **L'heure bat à la minute, et seulement à l'image.** `PauseInfoOverlay` arme un réveil à la
   minute suivante tant qu'il est visible ; monté mais invisible, il n'en tient aucun. L'horloge est
   injectable (`clock`) pour les tests.
3. **La fiche passe sous les chiffres.** Pour un épisode : série · saison · épisode en surtitre, puis
   le titre, la ligne de dates et de genres, le résumé. Pour un film : son logo, puis accroche,
   résumé, réalisation et distribution comme avant. « En pause », la date et « Fin vers » montent
   en haut à droite.
4. **L'épisode suivant est une carte couchée à droite de la fiche** (image 16:9 à gauche du texte).
   Dans une fenêtre où elle ne laisserait pas 360 de colonne à la fiche, elle s'efface.
5. **La barre du temps prend toute la largeur et se coupe à chaque chapitre**
   (`PauseInfoContent.chapterMarks`, les mêmes repères que la barre du lecteur). Un repère trop
   près d'un bord ou de son voisin ne coupe rien. Sans chapitre, un seul trait.

Contredit l'ADR-0137 sur son point 7 (« un voile plat, dense à gauche, qui laisse la droite de
l'image visible ») : l'image ne se voit plus que dans les chiffres. Le reste d'ADR-0137 tient : cinq
secondes de calme, aucun geste pris, pas sur un téléphone, rien demandé au serveur.

### Écarté

- **L'image de l'épisode chargée et découpée** (comme la maquette, qui la fait défiler) : une
  requête de plus, et une image qui ne serait pas celle où l'on s'est arrêté.
- **Un défilement lent des chiffres** contre le marquage des écrans OLED : l'heure change déjà
  chaque minute, et une animation sans fin tiendrait le moteur de rendu éveillé pendant toute une
  pause.
- **La dernière réplique en citation** (maquettes Mix 1 et 3) : elle demande une piste de
  sous-titres, absente d'une bonne part de la bibliothèque.

## Conséquences

- Le calque (`saveLayer`) couvre l'écran tant que la pause dure à l'image. Il ne se repeint qu'à la
  minute. À vérifier sur un téléviseur d'entrée de gamme et en mode léger.
- Sur le web, la vidéo est une vue de la plateforme : à vérifier qu'elle paraît bien dans les
  chiffres.
- Les voiles `pauseInfoSideScrim` et `pauseInfoBottomScrim` disparaissent d'`OnyxChromeTheme`.
- Le surtitre « Vous regardez » ne s’affiche plus sur cet écran ; la chaîne reste, le calendrier
  s’en sert.
