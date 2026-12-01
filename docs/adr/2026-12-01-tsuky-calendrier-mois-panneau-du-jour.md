# Vue Mois du calendrier bureau : grille d'affiches et panneau du jour

- **Statut :** accepté
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/calendar/widgets/calendar_month_view.dart`, `calendar_month_cell.dart`, `calendar_month_day_panel.dart`, `calendar_month_day_hero.dart`, `calendar_month_navigation.dart`, `app/lib/l10n/en.dart`, `app/test/calendar_month_navigation_test.dart`, `app/test/calendar_screen_test.dart`, `app/lib/screens/calendar/calendar_entry_launch.dart`, `app/lib/screens/library/season_detail_screen.dart`, `app/lib/screens/library/season_episode_focus.dart`, `app/lib/screens/home/home_calendar_row.dart`.
- **Amende :** `2026-11-30-tsuky-calendrier-refonte-programme.md` (§3, vue Mois avec bulle au survol).

## Contexte

1. La vue Mois livrée avec la refonte Programme affichait des lignes de titres dans chaque case et ouvrait le détail d'un jour dans une bulle au survol. On jugeait la grille peu lisible, la bulle se refermait dès que la souris quittait la case, et au toucher il fallait un clic pour l'ouvrir puis un autre pour la fermer.
2. Quatre pistes ont été maquettées (épurée, affiches, élastique, mois + journée). La piste D, « Mois + journée », a été retenue puis approfondie : grille compacte et panneau du jour toujours visible.

## Décision

Contredit le §3 de `2026-11-30-tsuky-calendrier-refonte-programme.md` parce que le détail d'un jour doit rester affiché sans dépendre du survol :

1. **Grille :** chaque case montre le numéro du jour, un point vert quand une sortie est déjà sur le serveur, jusqu'à trois affiches en éventail (une par œuvre, via `groupCalendarEntriesByShow`) et le titre de la première œuvre. Il est suivi de « +N » pour les autres œuvres, ou de « N ép. » pour une saison sortie d'un coup. Les affiches prennent la place que la case leur laisse (de 24 à 60 px de large, `_CellReleases.posterWidthFor`) : elles grandissent avec la fenêtre, et quand une case est trop basse pour 24 px, elles s'effacent et le titre reste. Seule la sélection a un contour clair. Aujourd'hui garde un liseré d'accent.
2. **Panneau du jour (`MonthDayPanel`), 380 px à droite de la grille :**
   - En-tête : la distance au jour (« Aujourd'hui », « Dans 3 jours »), la date, le nombre de sorties et de sorties disponibles, et deux flèches vers le jour précédent ou suivant **qui a une sortie** (`adjacentReleaseDay`).
   - La première œuvre du jour est mise en avant (`MonthDayHero`) : image 16:9, badge d'épisode, heure, provenance, titre et épisode. Elle reprend les actions du bandeau Programme (`ProgramSpotlightActions` : lecture, reprise, revoir la saison, fiche). Une saison sortie d'un coup ajoute une pastille par épisode, qui lance l'épisode s'il est là et ouvre sa fiche sinon.
   - Les autres œuvres du jour suivent en lignes compactes (`MonthDayEntryRow`), avec lecture directe quand elles sont disponibles.
   - Un jour vide le dit et propose la prochaine sortie. Un clic sur cette proposition sélectionne son jour.
   - « Ensuite » liste les quatre prochaines œuvres après le jour sélectionné (`upcomingGroupsAfter`). Un clic sélectionne leur jour.
3. **Navigation :** la souris qui reste 180 ms (`MonthDayCell.hoverSelectDelay`) sur une case du mois sélectionne son jour (`CalendarProvider.selectDate`), comme un clic ou un toucher. Le délai évite que chaque jour traversé en allant vers le panneau ne le remplace. Un jour du mois voisin ne se choisit qu'au clic : le survol changeait de mois, la grille se redessinait sous la souris et un autre jour se sélectionnait. À côté du panneau, les cases descendent jusqu'à 80 px pour qu'un mois de six semaines tienne sans défiler en 1280 × 800. Changer de mois sélectionne aujourd'hui si le mois visé le contient, sinon son 1er (`monthJumpTarget`). Avant, la sélection restait dans l'ancien mois.
4. **Fenêtre étroite :** sous 980 px de largeur utile, le panneau passe sous la grille et la page entière défile. Sur le côté, la grille tombait à des cases d'environ 60 px.
5. La bulle (`calendar_month_popover.dart`, `OverlayPortal` et minuteries de survol) est supprimée.
6. **Ouvrir une sortie mène à l'épisode :** `openCalendarEntry` ouvre la page de la saison de l'épisode (`SeasonDetailScreen.focusEpisodeNumber`), défilée jusqu'à lui et mise en évidence (`SeasonEpisodeFocus`), au lieu de la fiche de la série. Sans la saison sur le serveur (saison pas encore sortie), la fiche de la série reste le repli. Le défilement passe par le contrôleur de la page, pas par `ensureVisible` (`no_parallel_focus_system_test`).
7. **Accueil, « Cette semaine » :** les cartes sont les affiches partagées (`PosterCard`), avec survol, détail et focus télécommande. Le jour est une pastille sur l'affiche, et le clic ouvre la sortie comme dans le calendrier, au lieu de changer d'onglet.

## Conséquences

- La vue Mois n'a plus d'état propre (`StatelessWidget`). La sélection vit dans `CalendarProvider`, partagée avec Programme et l'ouverture depuis une fiche (`openCalendar(date:)`).
- Les règles de déplacement sont des fonctions pures testées dans `calendar_month_navigation_test.dart`.
- Les flèches du clavier ne changent pas de jour : la refonte dpad (ADR-0110) interdit d'ajouter des gestionnaires de touches dans les écrans. On passe d'une case à l'autre au Tab.
- La vue TV (`CalendarDisplayView`) et l'agenda mobile ne changent pas.
