# Refonte Option A du calendrier bureau : Programme, frise 14 jours et Mois illustré

- **Statut :** accepté
- **Date :** 2026-11-30
- **Portée :** `server/calendar/`, `server/handlers/calendar_tmdb.go`, `contract/calendar.json`, `app/lib/models/`, `app/lib/providers/calendar_provider.dart`, `app/lib/screens/calendar/`, `app/lib/l10n/en.dart`, `app/test/`.
- **Amende :** `2026-11-27-tsuky-calendrier-sorties-ui.md` (§2 sur la vue bureau et tablette).

## Contexte

1. La vue bureau initiale (`CalendarWeekView` + `CalendarMonthView` avec panneau latéral fixe) reprenait la grille d'un agenda de productivité : sept colonnes identiques avec des boîtes vides « Rien ce jour-là », des affiches portrait 2:3 étirées sur grand écran, une barre d'outils posée en `Wrap` sans filtres, et une vue Mois où les cases de 82 px ne laissaient voir que des miniatures de 22 px.
2. Le reste d'Onyx parle en bandeaux hero, vignettes 16:9 et rangées denses guidées par le contenu (`PROJECT_DESIGN.md`).
3. Sur le flux initial, `still_url` n'était renseigné que sur certains épisodes TMDB et manquait sur les épisodes lointains comme sur les films : utiliser `still_url` avec repli sur `poster_url` (2:3 vertical) faisait alterner les séries entre photogramme d'épisode et affiche verticale mal recadrée dans les cartes 16:9.

## Décision

Contredit le choix de la vue Semaine dans `2026-11-27-tsuky-calendrier-sorties-ui.md` parce que la densité variable par jour et les vignettes 16:9 s'accordent mieux avec le langage visuel d'Onyx :

1. **Images 16:9 homogènes (`backdrop_url`) et cadrage sans déformation :**
   - Le serveur (`server/handlers/calendar_tmdb.go`, `server/calendar/calendar.go`, `contract/calendar.json`) lit désormais le champ TMDB `backdrop_path` des séries et des films et expose `backdrop_url` (`w780`) sur chaque `Entry`.
   - Côté application, `CalendarEntry.landscapeImageUrl` renvoie exclusivement `backdropUrl` (identique pour tous les épisodes d'une même série, sans mélanger `still_url` et affiche). Lorsqu'aucun fond 16:9 n'existe (`backdropUrl == null`), `CalendarPoster` et `ProgramSpotlight` affichent l'affiche 2:3 sans recadrage centrée sur le dégradé du titre plutôt que de la tronquer en 16:9.
2. **Vue bureau par défaut — Programme (`CalendarProgramView`) :**
   - En-tête unifié (`CalendarDesktopHeader`) alignant le titre + résumé chiffré à gauche et les outils à droite : bascule `Programme | Mois`, filtres rapides `Tout | Séries | Films | Demandés` (`CalendarDesktopFilter`), et accès à « Gérer les séries suivies ».
   - Bandeau d'ouverture 16:9 (`ProgramSpotlight`) pour la prochaine sortie à venir (compte à rebours `J-N` / `Jour J`, raison du suivi, boutons « Voir la fiche » et « Lecture » ou « Revoir la saison N » via `SeasonDetailScreen`).
   - Frise collante de 14 jours (`ProgramStripHeaderDelegate` en `SliverPersistentHeader` épinglé sous la barre de la coquille) synchronisée dans les deux sens avec le défilement de la liste (`ValueNotifier<DateTime>`).
   - Liste par jour avec colonne de date à gauche, grille fluide de cartes 16:9 (2 à 4 colonnes), badges `Finale` / `Reprise` / `Nouvelle série`, bouton de lecture directe quand `ready`, et regroupement des jours vides sur une seule ligne discrète.
3. **Vue Mois épurée avec détail au survol (`CalendarMonthView` + `calendar_month_popover.dart`) :**
   - Suppression du panneau latéral fixe ainsi que des fonds d'affiches et pastilles `+1` dans les cases du mois.
   - Chaque cellule affiche des lignes intégrées (pastille de provenance `CalendarSourceDot` + titre de l'œuvre) adaptées à la hauteur disponible.
   - Le détail complet de la journée s'ouvre au survol de la souris (`OverlayPortal` + minuterie `AppMotion.track`/`AppMotion.micro` inspirée de `SeasonHoverPreview`, avec transfert vers le panneau et `TapRegion` pour la prise en charge tactile au toucher) via `MonthDayPopoverPanel`.
   - Capsule `< Aujourd’hui >` dans l'en-tête pour naviguer et revenir au mois courant (`CalendarProvider.goToToday`).
4. **Propagation des champs serveur :**
   - `CalendarEntry` reçoit `backdropUrl`, `stillUrl`, `episodeName` et `episodeType` depuis `CalendarFeedEntry`, avec `landscapeImageUrl` et `programSubtitle`.
   - L'agenda mobile (`CalendarAgendaView`) bénéficie également de ces champs pour ses vignettes 16:9.
   - Les vues Mobile Agenda (`< 700 px`) et TV (`CalendarDisplayView`) sont conservées dans leur structure respective.

5. **Passe de finition (même jour) :**
   - Sans `backdrop_url` (serveur pas encore à jour, films sans fond), le fond des vignettes 16:9 et du bandeau n'est plus le dégradé de teinte `calendarHueGradient`, sans rapport avec l'œuvre, mais l'affiche elle-même étirée, floutée et voilée (`CalendarPosterAmbient`). Le flou suit `glassBlurs` : coupé sur le web et en mode léger, où un voile plus dense le remplace. Un décodage minuscule seul ne suffit pas, TMDB ne servant rien sous 92 px.
   - La case du Mois et sa bulle regroupent les sorties par œuvre (`groupCalendarEntriesByShow`, par `showId`) : une ligne « L'impératrice remariée · 4 ép. » au lieu de quatre lignes identiques, et dans la bulle une vignette par œuvre suivie d'une ligne par épisode, avec sa propre lecture.
   - Aujourd'hui se marque par une pastille d'accent sur le numéro ; le contour clair ne marque plus que la journée ouverte. Les jours sans sortie s'effacent, et le 1er d'un mois porte son mois (« 1 déc. »).
   - `programSubtitle` ignore le nom générique « Épisode N » que TMDB donne aux épisodes pas encore titrés.
   - La frise lit la position des jours après la frame (et sous `topInset`) : elle surlignait le jour précédent, ou le dernier construit.

6. **Bandeau et frise d'après ce qui a été vu :**
   - Le bouton secondaire du bandeau ne propose plus « Revoir la saison N-1 » à l'aveugle. Il lit le point de reprise du serveur (`GET /api/shows/:id/resume`, via `LibraryProvider.loadResume`) : un épisode d'avant la sortie reste à voir → « Reprendre / Regarder S1 · É4 » en action principale ; tout est vu et la sortie ouvre une saison → « Revoir la saison N-1 » ; sinon rien. La règle est dans `spotlightCatchUpFor` (`calendar_spotlight_actions.dart`) ; tant que le serveur n'a pas répondu, aucun bouton.
   - Le bandeau perd son contour et son dégradé de teinte sous une image : l'anticrénelage du coin arrondi les faisait voir en liseré coloré.
   - La frise n'est plus bornée aux 14 premiers jours : flèches de part et d'autre pour passer aux 14 jours suivants ou précédents (jusqu'à la dernière sortie), pages alignées sur aujourd'hui (`programStripPageStart`), et la fenêtre suit le défilement de la liste. Un saut vers un jour pas encore construit avance par bonds d'un écran jusqu'à ce qu'il le soit, au lieu d'estimer une hauteur moyenne de ligne.

## Conséquences

- `CalendarViewMode.week` et `calendar_week_view.dart` sont remplacés par `CalendarViewMode.program` et `calendar_program_view.dart`.
- Tous les fichiers du module calendrier restent sous le plafond de 800 lignes (`file_size_guard_test.dart`) grâce au découpage entre en-tête, spotlight, frise, vue programme, vue mois et bulle mensuelle.
- `contract/calendar.json` et `CalendarFeedEntry` ajoutent le champ `backdrop_url` de manière rétrocompatible (chaîne vide par défaut sur les flux plus anciens).
