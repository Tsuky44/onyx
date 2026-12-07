# Sur un ordinateur, « En lecture sur un autre appareil » se range dans la barre du haut

- **Statut :** accepté. Couvert par les tests ; **pas encore regardé tourner dans l'app Windows**.
- **Date :** 2026-12-05
- **Portée :** `widgets/global/remote_playback_banner.dart` (`RemotePlaybackBanner.scroll`,
  `dockDelay`, `_dock`, `_offer`), `widgets/global/remote_playback_slot.dart` (`docked`,
  `onDismiss`), `widgets/global/remote_playback_dock_button.dart` (nouveau),
  `widgets/global/account_menu_route.dart` (`showAnchoredPanel`), `screens/shell/main_shell.dart`,
  `screens/shell/shell_desktop_header.dart`, `screens/home/home_screen.dart`.

## Contexte

ADR-0127 pose la notification « En lecture sur un autre appareil » en haut à droite de l'accueil,
par-dessus la page, « elle ne déplace rien ». Sur un téléviseur, le focus fait défiler la page par
bonds et la barre du haut a son bouton « Reprendre ici » (ADR-0136) : ça passe. Sur un téléphone,
elle est en bas, ramassée.

Retour de l'utilisateur sur PC : « quand je scrolle elle reste et est au-dessus de tout ». La
carte de 388 px restait fixe pendant que les rangées d'affiches défilaient dessous et la
recouvraient.

Cinq pistes ont été maquettées (barre du haut, bulle, carte qui défile avec la page, carte de
« Continuer à regarder », barre en bas). Choix de l'utilisateur : la barre du haut.

## Décision

Sur un ordinateur (une coquille large qui n'est pas un téléviseur) :

1. **La notification arrive comme avant** : la carte de verre en haut à droite de l'accueil, que
   l'on clique pour reprendre ou que la croix écarte.
2. **Elle se range au premier défilement de l'accueil, ou au bout de 8 s**
   (`RemotePlaybackBanner.dockDelay`). Elle quitte l'accueil par la droite et devient une
   pastille « Sur {appareil} » dans la barre du haut, avec l'affiche et un point vert (« en
   direct »).
3. **Rangée, elle le reste pour cette lecture.** Revenir en haut de la page ne la ressort pas ;
   une autre lecture (autre session ou autre épisode) s'annonce de nouveau sur l'accueil. Le
   compte à rebours ne court que quand l'accueil est vu.
4. **Un clic sur la pastille rouvre la même carte** sous elle, comme le menu du compte
   (`showAnchoredPanel`, extrait de `showAccountMenu`) : un clic reprend, la croix l'écarte.
5. **La place de la barre est celle du téléviseur** (`RemotePlaybackSlot`) : la coquille la
   possède, le bandeau la remplit, la barre la dessine. Elle gagne `docked` (la pastille n'existe
   que dans ce cas) et `onDismiss`. Comme le bouton du téléviseur, la pastille ne vaut que pour
   l'accueil : un autre onglet la retire.

Sans barre du haut (téléphone, tablette en portrait) ou sur un téléviseur, rien ne change.

## Conséquences

- Plus rien ne recouvre les rangées de l'accueil d'un ordinateur passé les premières secondes.
- Une lecture qui démarre ailleurs pendant qu'on est au milieu de l'accueil s'y montre quand même :
  c'est une nouvelle, et le défilement suivant la range.
- « Piloter » n'est pas proposé dans la carte d'un ordinateur : la barre a déjà son bouton
  d'appareil piloté.
