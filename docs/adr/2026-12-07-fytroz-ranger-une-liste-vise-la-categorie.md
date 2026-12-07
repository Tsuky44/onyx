# Ranger une liste vise la catégorie, pas l'affiche

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-07 après essai (« quand je glisse au
  niveau de la catégorie ça doit la drop dedans » ; « pouvoir glisser en dessous des catégories
  pour le sortir » ; « par défaut ça le met à la fin sauf si tu le places vraiment bien » ;
  « plus fluide, la création de catégorie » ; « ça marche pas sur web »). Vérifié par les tests de
  l'app et dans un navigateur réel (Chromium, build WebAssembly, souris et tactile émulé) contre
  un serveur local ; **pas encore vu sur un téléphone ni un iPad**.
- **Date :** 2026-12-07
- **Portée :** `app/lib/screens/lists/` : `list_drop_target.dart` (nouveau),
  `hooks/list_drag_board.dart` (nouveau), `hooks/layout_shift.dart` (nouveau),
  `hooks/list_organize_session.dart` (nouveau), `widgets/list_drag_tile.dart` (nouveau),
  `widgets/list_sections_sliver.dart`, `widgets/list_section_header.dart`,
  `widgets/list_item_card.dart`, `list_section_actions.dart`, `list_detail_view.dart`. Rien ne
  change sur le serveur.
- **Remplace** les points 8 et 10 de l'ADR
  `2026-12-06-fytroz-les-listes-se-rangent-par-categories` (le mode « Organiser » et la façon de
  glisser). Le reste de cette ADR tient.

## Contexte

La première version donnait une zone de dépôt à chaque affiche et à chaque en-tête (`DragTarget`).
À l'essai, c'était viser petit : un titre lâché entre deux affiches, à côté de la dernière ou sous
la grille ne tombait nulle part, alors qu'on était visiblement « dans » la catégorie. Sortir un
titre de sa catégorie demandait qu'il reste déjà un titre hors catégorie, sinon le groupe ne
s'affichait pas. Créer une catégorie ouvrait une fenêtre pour un seul mot. Et la saisie de
l'affiche se décidait d'après l'appareil (`AppPlatform.isMobile`), faux dans tout navigateur : sur
un téléphone ou une tablette en web, le glissé partait au premier mouvement du doigt et se battait
avec le défilement de la page.

## Décision

1. **La cible se calcule à partir du pointeur** (`resolveDrop`, fonction pure), plus par zone de
   dépôt. Le plateau (`ListDragBoard`) connaît la place à l'écran des en-têtes et des affiches ;
   une catégorie est la bande qui va de son en-tête à l'en-tête suivant, vide compris.
2. **Dans la catégorie, à la fin par défaut.** Le titre ne s'insère entre deux affiches que si le
   pointeur est à la hauteur d'une rangée : il se pose alors devant la première affiche dont il
   n'a pas passé le milieu. Un filet montre l'endroit, le bac de la catégorie s'allume.
3. **« Sans catégorie » ferme toujours la page quand on range**, même vide, et sa bande descend
   jusqu'au bas de l'écran : lâcher sous les catégories sort le titre de la sienne.
4. **Rien ne bouge pendant qu'on tient un titre.** Pas de réagencement en direct : une page qui se
   déplace sous le pointeur déplace aussi ce qu'il vise. Les affiches glissent à leur place une
   fois le titre lâché (`LayoutShift`, `ShiftedBox`), celle qu'on lâche depuis le pointeur.
5. **Une catégorie se crée sans fenêtre.** « Nouvelle catégorie » la crée tout de suite sous un nom
   proposé (`nextSectionName` : « Phase 3 » après « Phase 2 », sinon « Catégorie N »), ouvert à la
   saisie dans son en-tête, texte sélectionné. Entrée ou un appui ailleurs valide, Échap renonce.
   Renommer se fait au même endroit, par un appui sur le nom. La fenêtre ne reste que pour
   « Ranger dans… → Nouvelle catégorie… », là où la liste ne se range pas à l'écran.
6. **Une bande « Nouvelle catégorie » suit la dernière catégorie.** Un appui en ouvre une, un
   titre lâché dessus l'ouvre et s'y range.
7. **C'est le pointeur qui choisit la saisie, pas l'appareil.** Souris et pavé tactile : l'affiche
   part dès qu'on la tire. Doigt et stylet : après 250 ms d'appui, pour laisser défiler la page.
   Deux `Draggable` emboîtés, chacun limité à ses pointeurs. Un navigateur sur téléphone se range
   donc au doigt, un portable tactile des deux façons.
8. **Toujours sans dépendance.** `Draggable` de Flutter pour le geste et l'image sous le doigt ;
   plus de `DragTarget`.

## Conséquences

- En mode « Organiser », une affiche ne se soulève plus au survol et ne s'ouvre pas : c'est un
  objet qu'on saisit. Son menu (clic droit) reste.
- Les catégories se replient aussi pendant qu'on range (chevron) : un titre lâché sur une
  catégorie repliée va à sa fin.
- Lâcher au-dessus de la première catégorie range dans celle-ci. Il n'y a pas de geste pour
  annuler un glissé en cours autre que de lâcher le titre là où il était.
- L'ordre des catégories se change toujours par les flèches de l'en-tête, pas en glissant
  l'en-tête.
- `LayoutShift` anime tout déplacement d'un `ShiftedBox` dans la page tant qu'on range : aussi une
  catégorie qui monte, une fenêtre redimensionnée. Sous « réduire les animations », tout se pose
  d'un coup.
- « Ça marche pas sur web » : reproduit sur la version précédente dans un navigateur tactile
  (Chromium, tactile émulé). Un balayage sur une affiche, pour défiler, la saisissait et la
  rangeait ailleurs, et la page ne défilait pas. À la souris, build JS comme WebAssembly, la
  version précédente marchait. Le point 7 corrige le cas tactile : même scénario rejoué, la page
  défile et l'appui tenu saisit l'affiche.
