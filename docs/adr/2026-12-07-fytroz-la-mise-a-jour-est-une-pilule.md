# La mise à jour est une pilule en bas de l'écran, plus un dialogue

- **Statut :** accepté, choisi par l'utilisateur le 2026-12-07 sur prototype (piste 3, variante 3C
  « Pilule »), puis « quand ça dl sur la c3 met la vitesse de dl etc sous télécharger ». Vérifié par
  les tests de l'app et par des captures de chaque état. Pas encore vu sur un appareil.
- **Date :** 2026-12-07
- **Portée :** `app/lib/widgets/global/app_update_dialog.dart`,
  `app/lib/widgets/global/app_update_pill.dart`, `app/lib/utils/download_speed.dart`.
- **Amende :** l'ADR `2026-12-03-tsuky-mise-a-jour-depuis-github` (la mise à jour s'annonce par un
  dialogue) et l'ADR-0128 pour ce seul cas : hors téléviseur, la mise à jour ne passe plus par le
  cadre de dialogue commun.

## Contexte

Une mise à jour s'annonçait par un dialogue modal : tant qu'il était ouvert, on ne pouvait ni
parcourir la bibliothèque ni lancer un film, et le téléchargement (plusieurs dizaines de Mo)
gardait l'écran pris. Le dialogue ne disait pas non plus à quelle vitesse le fichier arrivait ni
combien de temps il restait.

## Décision

1. **Hors téléviseur, une pilule posée sur l'overlay racine.** `showAppUpdateDialog` garde sa
   signature et ses appelants ; il insère une `OverlayEntry` au-dessus de toutes les routes, alignée
   en bas à droite sur grand écran, en bas au centre au-dessus de la barre d'onglets sur téléphone.
   Elle ne prend que sa propre surface : le reste de l'app reste utilisable pendant tout le
   parcours.
2. **Une forme par moment.** Large pour ce qui demande un choix (proposition, mise à jour prête,
   échec), repliée sur une ligne pendant le travail (téléchargement, installation), réduite à un
   rond au redémarrage. Un seul widget de dessin (`AppUpdatePill`) qui ne connaît ni le réseau ni
   l'installateur ; la logique reste dans `_AppUpdateDialog`.
3. **La marée dit l'avancement.** Le fond de la pilule se remplit de gauche à droite avec la
   progression, puis se vide pendant le décompte avant redémarrage. Sa couleur est l'accent de
   l'app en dégradé (« Comète », choisie par l'utilisateur parmi douze teintes de la palette) :
   8 % à gauche, 60 % au front, tendu sur la largeur de la marée. Le front est toujours le point
   le plus clair, et le texte clair posé dessus garde plus de 6:1 de contraste. Le premier bleu,
   un aplat hors palette (`#0A63C9`), a été écarté : « elle est pas top ».
4. **Sous « Téléchargement… », le débit.** La ligne dit la vitesse, ce qui est arrivé sur le total
   et le temps restant (« 4 Mo/s · 26 Mo sur 61 Mo · 9 s »). `DownloadSpeedMeter` mesure par
   fenêtres d'une demi-seconde et lisse, pour que le chiffre ne saute pas à chaque paquet ; tant
   qu'il n'a pas de mesure, la ligne ne montre que les tailles.
5. **Jamais par-dessus un film.** Tant qu'un lecteur est ouvert (`PlayerPresence`), la pilule est
   cachée et son décompte arrêté : le téléchargement continue, mais l'app ne redémarre pas au
   milieu d'une lecture. Le décompte repart à la fermeture du lecteur, sauf s'il a été annulé.
6. **Une seule à la fois.** Un second appel pendant qu'une pilule vit rend le même futur et n'en
   pose pas une deuxième.
7. **Le téléviseur garde le dialogue.** Une télécommande n'atteint pas un overlay posé hors de la
   page ; sur TV, le même état s'affiche dans le dialogue modal d'avant, inchangé.

## Options écartées

- **Les autres variantes du prototype** (bandeau « Marée haute », « Liseré », « Éclat ») : la
  pilule est celle qui prend le moins de place pendant le téléchargement, le moment le plus long.
- **Un `SnackBar`.** Il appartient à un `Scaffold`, disparaît au changement de page et ne sait pas
  changer de forme ni porter une progression.
- **Garder le dialogue et permettre de le réduire.** Deux présentations à tenir pour le même état,
  et le premier contact resterait bloquant.
- **Laisser le décompte courir pendant une lecture.** Un redémarrage au milieu d'un film est la
  pire issue possible d'une mise à jour.

## Conséquences

- La minuterie d'une seconde du décompte reste dans `app_update_dialog.dart`, toujours en liste
  blanche de `no_offscreen_polling_test.dart`.
- iOS et tvOS n'ont pas de mise à jour intégrée (les magasins s'en chargent) : la pilule concerne
  Windows, macOS et Android.
- Refuser (« Plus tard ») ou fermer retire la pilule par un fondu ; fermer pendant le
  téléchargement l'annule tout de suite.
- Tests : `app/test/app_update_pill_test.dart` (formes, débit, annonce d'accessibilité) et
  `app/test/app_update_overlay_test.dart` (page utilisable sous la pilule, une seule pilule, cachée
  sous un lecteur).
