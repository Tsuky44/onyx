# Les messages naissent du geste, ce qui arrive seul va dans la cloche

- **Statut :** accepté, choisi par l'utilisateur le 2026-12-08 sur maquettes (sept pistes) :
  « fait la 5 elle est très bien, et les notif global alors ça met dans la cloche ». Écrit sans
  SDK Flutter sur le poste : ni `flutter analyze` ni `flutter test` lancés en local, la CI
  tranche. Pas encore vu sur un appareil.
- **Date :** 2026-12-08
- **Amendé** par `2026-12-25-fytroz-les-reponses-ont-une-place-fixe.md` : les points 2 et 3 ne
  valent plus, la bulle a une place fixe.
- **Portée :** `app/lib/services/notices/`, `app/lib/widgets/global/notices/`,
  `app/lib/main.dart` (qui pose `NoticeRoot`, `widgets/global/notices/notice_root.dart`), les trois en-têtes de la coquille
  (`shell_desktop_header.dart`, `mobile_top_bar.dart`, `shell_tv_header.dart`),
  `app/lib/widgets/global/onyx_toast.dart`, `showSettingsSnack`, et chaque écran qui montrait un
  `SnackBar`.
- **Remplace :** le `SnackBar` de Material et la capsule `showOnyxToast` de l'ADR-0161 comme
  moyen de dire un message. **Amende** l'ADR-0161 : `showOnyxToast` reste un nom, il passe par
  le nouveau service.

## Contexte

Un message était un `SnackBar` : une barre grise sur toute la largeur, sans icône, posée par
130 appels différents (« 22 épisodes marqués vus »). L'utilisateur la trouvait laide. Pire, elle
s'affichait pendant la lecture d'un film : le messager de l'app est à la racine
(`rootMessengerKey`), si bien qu'un message parti juste avant « Lire », arrivé après un `await`,
ou envoyé par la session distante (« Salon TV ne répond plus ») se posait sur le `Scaffold` du
lecteur.

## Décision

1. **Un seul chemin, deux sortes de messages.** `Notices.confirm` répond à un geste ;
   `Notices.announce` dit ce qui arrive sans geste. Plus aucun écran ne construit de
   `SnackBar` (gardé par `test/no_snackbar_test.dart`).
2. **La réponse naît du geste (piste « Ancrée »).** Une bulle part du rectangle du bouton
   touché, blanche comme lui, et s'étire en capsule charbon centrée sur lui ; la marée d'accent
   de la pilule de mise à jour (« Comète », 8 % à 60 %) s'y retire pendant sa vie, puis la
   capsule se replie dans le bouton. Quatre secondes, six avec une action (ADR-0160 §6) ; le
   survol arrête le temps.
3. **Le geste se retrouve tout seul.** Les appelants ne disent pas quel bouton a été pressé : un
   `Listener` à la racine retient le dernier appui, un écouteur de `FocusManager` le dernier
   déplacement du focus (clavier, télécommande) ; le plus récent des deux, s'il date de moins de
   douze secondes, est l'ancre (`NoticeAnchor`). Un appelant peut aussi donner son `context`.
   Sans ancre, la bulle monte du bas de l'écran, au-dessus de la barre d'onglets d'un téléphone.
4. **Ce qui arrive seul va dans la cloche.** Une cloche dans la barre du haut (bureau,
   téléphone, télé) garde l'historique, par compte, dans les préférences (60 lignes, 14 jours).
   L'annonce tombe en carte sous la cloche, se laisse lire quatre secondes, puis s'y engouffre ;
   la cloche oscille et sa pastille compte ce qui n'a pas été vu. Ouvrir la cloche, c'est avoir
   vu. Annoncent aujourd'hui : la session distante qui perd la télé, et un titre demandé devenu
   disponible (`MediaRequestsProvider.refreshMine`, comparé à la lecture précédente).
5. **Jamais sur un film.** Tant que `PlayerPresence` dit qu'un lecteur est ouvert, la couche ne
   dessine rien et le service retient tout. À la fermeture : la dernière réponse encore fraîche
   (moins de dix secondes) se pose en bas de l'écran, les autres sont jetées (« Annuler » sous un
   film fini il y a une heure n'a plus de sens) ; un échec ne se jette pas, il va dans la
   cloche ; les annonces de la lecture volent vers la cloche, en une seule (« 3 notifications
   pendant ta lecture ») quand il y en a plusieurs.
6. **Une couche au-dessus des routes.** `NoticeLayer` est posée dans le `builder` de
   `MaterialApp`, au-dessus du `Navigator` : un message survit à l'écran qui l'a lancé et se
   voit au-dessus d'un dialogue. Elle ne prend que la surface de ce qu'elle montre.
7. **Le téléviseur parle sans bouton.** Une télécommande n'atteint pas ce qui est posé
   au-dessus des pages (ADR de la pilule, §7) : sur TV, la bulle et la carte n'ont pas
   d'action. La cloche, elle, est dans l'en-tête, atteignable au D-pad.

## Options écartées

- **Les six autres pistes des maquettes** (Comète, Île, Pile, Liseré, Cloche seule, Orbe) :
  l'utilisateur a pris l'ancrée pour les gestes et la cloche pour le reste.
- **Faire dire à chaque bouton sa confirmation** (le bouton qui se transforme lui-même) : plus
  de cent appelants à reprendre, et beaucoup répondent après la fermeture du menu qui portait le
  bouton. La bulle partie du point touché donne le même effet sans toucher aux boutons.
- **Garder le `ScaffoldMessenger` et filtrer pendant la lecture** : la file du messager ne sait
  ni retenir, ni résumer, ni changer de forme ; et un `SnackBar` disparaît avec sa page.

## Conséquences

- `showOnyxToast`, `showOnyxToastOn` et `showSettingsSnack` gardent leur signature pour le code
  écrit ailleurs ; ils passent par `Notices.confirm`.
- Une ligne de la cloche ne garde pas d'action après un redémarrage : une fonction ne s'écrit pas
  dans les préférences.
- La cloche ne voit un titre arrivé que si l'app relit les demandes du compte (onglet Demandes
  monté). Les notifications système (ADR-0059, ADR-0077) restent à part.
- `Notices.confirm` rend un numéro : `Notices.dismiss(id)` replie une attente qui a eu sa réponse
  (« Demande de 12 titres en cours… »), sans toucher une bulle qui l'a remplacée.
- Un banc de test sans `NoticeLayer` lit la bulle dans le service (`test/support/notice_bench.dart`).
- Tests : `test/notice_center_test.dart` (file pendant la lecture, résumé, cloche, compte),
  `test/notice_layer_test.dart` (la bulle, la carte, rien sous un lecteur),
  `test/no_snackbar_test.dart` (plus de `SnackBar` hors du service).
