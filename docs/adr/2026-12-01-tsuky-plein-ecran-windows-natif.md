# Sous Windows, le plein écran est tenu par le runner et non par window_manager

- **Statut :** accepté, à la demande de l'utilisateur (« revoie tout cette partie »). Vérifié en
  test côté Dart et dans l'app lancée (entrées, sorties, « Agrandir », glisser l'image) ; la
  peinture invisible des bords dans le lecteur (point 7) reste à voir dans l'app.
- **Date :** 2026-12-01
- **Auteur :** tsuky
- **Portée :** `app/windows/runner/window_full_screen.{h,cpp}`, `window_frame_paint.h` (nouveaux),
  `flutter_window.{h,cpp}`, `video_backdrop.h`, `app/lib/utils/win32_video_window_io.dart`,
  `app/lib/utils/window_controls_io.dart`, `window_controls_web.dart`, `window_frame_state.dart`,
  `full_screen_switch.dart` (nouveau), `widgets/global/window_caption_buttons.dart`,
  `screens/player/player_screen_chrome.dart`, `player_screen_flow.dart`,
  `widgets/onyx/onyx_chrome_buttons.dart`, `services/desktop_picture_in_picture_io.dart`.
- **Prolonge** l'ADR-0157 (contrôles de la fenêtre dans l'en-tête de verre) et l'ADR-0061 (fenêtre
  de mpv recollée à chaque `WM_WINDOWPOSCHANGED`).

## Contexte

Dans le lecteur sous Windows, le bouton plein écran finissait par ne plus rien faire, et la
fenêtre ne se déplaçait plus. Le plein écran passait par `windowManager.setFullScreen` (window_manager
0.5.2), dont le code natif garde trois états à lui, qui se désaccordent de la fenêtre réelle :

1. **`is_frameless_` reste vrai.** Entrer en plein écran depuis une fenêtre normale la passe « sans
   cadre ». En sortir ne remet le drapeau à faux que si la fenêtre n'est pas agrandie. Une fenêtre
   agrandie pendant le plein écran (bouton « Agrandir » de la barre qui sort par-dessus le lecteur,
   double-clic sur cette barre, Win + Haut) le garde donc pour toujours, et l'entrée suivante saute
   tout son travail (`if (!is_frameless_)`) : le bouton ne fait plus rien, la fenêtre perd ses
   bords de redimensionnement.
2. **`last_state` reste à « plein écran ».** Sortir du plein écran d'une fenêtre agrandie ne
   repasse jamais par `SIZE_RESTORED` : tous les événements suivants (agrandie, réduite, restaurée)
   sont avalés, et « Agrandir / Restaurer » de l'en-tête affiche l'inverse de la fenêtre.
3. **« Réduire » est ignoré en plein écran**, sans rien dire, et glisser la barre du haut en plein
   écran déplaçait une fenêtre sans cadre de la taille de l'écran.

S'ajoutaient côté Dart une bascule qui lisait l'état puis écrivait son contraire, sans file : deux
demandes rapprochées (double-clic et touche F) se marchaient dessus.

## Décision

1. **Le runner tient le plein écran** (`WindowFullScreen`), à la manière de Chromium : un seul
   drapeau, le style, le style étendu et la place d'avant gardés à l'entrée. Une fenêtre agrandie
   n'est plus « agrandie » pendant le plein écran (Windows la remettrait dans la zone de travail),
   et sa place d'avant est la place normale que Windows garde pour elle. Chaque passage se fait
   **d'un seul pas** (`SetWindowPlacement`), animations de DWM coupées : passer par la petite
   taille faisait rapetisser puis regrandir la fenêtre, avec un cadre à l'ancienne entre les deux.
   La sortie rend la fenêtre à la taille et à l'état (agrandie ou non) d'avant. Dart lui parle par le canal
   `onyx/window_full_screen` (`isFullScreen`, `setFullScreen`) et il prévient Dart de chaque
   changement (`fullScreenChanged`).
2. **Il voit les messages avant window_manager.** En plein écran : toute la fenêtre est zone
   cliente (`WM_NCCALCSIZE`), « Agrandir » sort du plein écran agrandie, Win + Bas en sort,
   « Déplacer » en sort à la taille d'avant **sous la souris** puis laisse Windows déplacer la
   fenêtre, « Redimensionner » est refusé. Après chaque `WM_WINDOWPOSCHANGED` (écran rebranché,
   changement d'échelle, Win + Maj + flèche), la fenêtre recouvre son écran.
3. **window_manager garde tout le reste** (agrandir, réduire, déplacer, barre masquée), et ne voit
   plus jamais son propre plein écran sous Windows : ses états ne se désaccordent plus. macOS garde
   celui de window_manager, qui y est natif.
4. **L'état du plein écran est suivi** (`WindowFrameState.fullScreen`) et non relu après nos
   clics : le bouton du lecteur passe à « Quitter le plein écran », et dans la barre du haut le
   bouton du milieu en fait sortir. Dans le navigateur, l'événement `fullscreenchange` le suit.
5. **Les demandes passent une à une** (`FullScreenSwitch`) ; chacune relit l'état à son tour.
6. **Quitter le lecteur sous Windows quitte le plein écran**, comme dans le navigateur : hors du
   lecteur, plus aucun bouton ne permettait d'en sortir.
7. **Le cadre que Windows peint lui-même ne se voit jamais** (`window_frame_paint.h`). Autour de
   la zone cliente il ne reste que les bords de redimensionnement, que DWM rend invisibles ; mais
   Windows y peint toujours son cadre « Windows Basic » (bleu clair, « Windows 7 »), et cette
   peinture se voit dès que DWM ne dessine plus le cadre. En plein écran et pendant un passage,
   `WM_NCPAINT` et les deux messages non documentés du moteur de thèmes (`0xAE`, `0xAF`) sont
   bloqués, comme dans Chromium. Dans le lecteur, où la fenêtre est composée transparente
   au-dessus de mpv (ADR-0061), les bords sont peints en noir GDI, d'alpha nul, donc invisibles :
   Dart pose la propriété `OnyxSeeThrough` et fait repeindre le cadre à chaque changement.

Écartés :

- **Monter window_manager en 0.7.x** : rien ne dit que son plein écran Windows a changé de modèle
  (non vérifié), et la montée touche toutes les plateformes de bureau.
- **Corriger window_manager par une surcharge de dépendance** : un plugin à maintenir à la main,
  pour garder un modèle (« sans cadre », « dernier état ») qui est la cause du problème.

## Conséquences

- Les passages n'ont plus d'animation : le plein écran apparaît d'un coup, comme dans un lecteur
  vidéo.
- Dans le lecteur, les bords de redimensionnement n'ont plus d'ombre ni de bordure DWM : ils sont
  transparents.
- `test/full_screen_switch_test.dart` épingle la file des bascules ; `window_caption_buttons_test`
  épingle « Quitter le plein écran » dans la barre du haut. Le comportement natif ne se teste qu'à
  la main : entrer et sortir depuis une fenêtre normale puis agrandie, « Agrandir » et « Réduire »
  pendant le plein écran, glisser l'image en plein écran, Win + Maj + flèche vers un autre écran.
