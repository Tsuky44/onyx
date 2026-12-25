# Les réponses à un geste ont une place fixe

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-25 : « elle est bien en design mais
  souvent positionner n'importe comment, refait un truc de plus propre ».
- **Date :** 2026-12-25
- **Portée :** `app/lib/widgets/global/notices/` (`notice_bubble.dart`, `notice_floor.dart`,
  `notice_style.dart`, `notice_root.dart`), `app/lib/services/notices/`, et les trois barres qui
  flottent en bas de l'écran (`remote_mini_player.dart`, `app_update_dialog.dart`,
  `list_detail_screen.dart`).
- **Contredit** les points 2 et 3 de l'ADR
  `2026-12-08-fytroz-notifications-ancrees-et-cloche.md` : la bulle ne naît plus du bouton touché.
  Le reste (un seul chemin, la cloche, rien sur un film) ne change pas.

## Contexte

La bulle se centrait sur le dernier appui, ou sur ce qui avait le focus, s'il datait de moins de
douze secondes. Ce point n'est souvent plus le bon : le menu s'est refermé, la page a défilé, la
réponse du serveur a tardé, ou un focus s'est déplacé tout seul. La bulle sortait alors au milieu
de l'écran, contre un bord, ou sur ce qu'on était en train de lire, et jamais au même endroit.

Elle coupait aussi son texte (« Plus d'autre idée ce … ») : la largeur était mesurée avec un style
sans police ni approche, et le texte dessiné avec celles du thème.

## Décision

1. **Une seule place : en bas, au centre.** Sur un téléphone, au-dessus de la barre d'onglets ;
   ailleurs, à 28 points du bas. Le haut de l'écran reste à ce qui arrive sans geste (la cloche).
2. **Elle ne couvre pas ce qui est déjà là.** Une barre posée en bas s'enveloppe dans
   `NoticeFloor` ; la bulle se pose au-dessus, et au-dessus du clavier. Une barre sous une autre
   page ne compte pas.
3. **Le dessin ne change pas** : le disque blanc qui s'étire en capsule, la marée d'accent qui se
   retire. Elle monte de quelques points au lieu de traverser l'écran.
4. **Un message ne se coupe plus.** `NoticeStyle` dit sa police et son approche, donc la mesure et
   le dessin sont les mêmes ; un message long prend deux lignes.
5. **Un appui ou un glissement vers le bas la replie**, pour voir ce qu'elle couvre.

## Options écartées

- **Garder l'ancrage et poser la bulle à côté du bouton** : le point retenu resterait faux dans
  les mêmes cas, et la place changerait toujours.
- **En haut au centre** : c'est la place de l'en-tête, de la cloche et de ses annonces, et de la
  Dynamic Island d'un iPhone.

## Conséquences

- `NoticeAnchor`, l'écoute des appuis à la racine et celle du focus disparaissent, comme le
  paramètre `anchor` de `Notices.confirm`.
- Une nouvelle barre flottante en bas de l'écran s'enveloppe dans `NoticeFloor`.
- Tests : `test/notice_layer_test.dart`.
