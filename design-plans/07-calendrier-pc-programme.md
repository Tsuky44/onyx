# 07 : Calendrier PC, vue « Programme » et Mois repensé

Prompt d'implémentation autonome. Écrit contre `504f84c` (branche `tsuky`, 2026-11-29).

---

Implémente la **proposition A « Programme »** pour la vue bureau de l'onglet « À venir », avec le **Mois repensé de la proposition C** derrière la bascule.

## Référence visuelle

`design-plans/onyx-calendrier-pc-propositions.html` : section « PROPOSITION A », onglets « Programme » et « Bascule Mois ». Ouvre-la dans un navigateur, c'est la cible. L'écran est dessiné à 1280 x 800 et les tailles en px sont celles de l'app.

## Avant de coder

1. Charge le skill `onyx-engineering`.
2. Lis `docs/adr/2026-11-27-tsuky-calendrier-sorties-ui.md` et `docs/adr/2026-11-27-tsuky-calendrier-sorties-serveur.md`.
3. Lis `app/lib/screens/calendar/` en entier, `app/lib/providers/calendar_provider.dart`, `app/lib/models/calendar.dart` et `app/lib/models/calendar_feed.dart`.

## Périmètre

- Bureau et tablette uniquement (`>= 700 px`, hors `TvScope`), aiguillés dans `CalendarScreen`.
- Ne change pas l'Agenda mobile (`calendar_agenda_view.dart`) ni la vue TV (`calendar_display_view.dart`). Tu peux en extraire des briques partagées.

## 1. Données

- `CalendarEntry` : ajouter `stillUrl` (`String?`), `episodeName` (`String?`) et `episodeType` (`String?` : `premiere`, `finale` ou null).
- `CalendarProvider._toEntry` : les remplir depuis `CalendarFeedEntry` (`stillUrl`, `episodeName`, `episodeType`), une chaîne vide devient null. `_addOptimisticEntry` les laisse à null.
- Image 16:9 : `stillUrl`, sinon `posterUrl` en `BoxFit.cover`, sinon le dégradé `calendarHueGradient`. Étendre `CalendarPoster` plutôt que créer un widget concurrent.

## 2. Mode d'affichage

- `CalendarViewMode { week, month }` devient `{ programme, month }`. `programme` est le mode par défaut.
- Supprimer `calendar_week_view.dart`. Retirer `shiftWeek` et `weekStart` du provider s'ils n'ont plus d'usage : vérifie `home_calendar_row.dart`, `openCalendar` et les tests.
- `openCalendar(date:)` : le Programme défile jusqu'à ce jour, et le Mois se place sur ce mois.

## 3. Vue Programme (nouveau `calendar_programme_view.dart`)

De haut en bas, avec la marge `AppLayout.pagePadding(context)` :

**a. En-tête de page (partagé avec le Mois : `CalendarDesktopHeader`)**
- À gauche : le titre « À venir » (`AppType.display`, w800), puis un sous-titre « {n} sorties d'ici le {date} · {m} séries suivies » (`footnote`, `textSecondary`).
- À droite, sur une seule ligne :
  - le segment « Programme | Mois » ;
  - un séparateur vertical de 1 px ;
  - les puces de filtre « Tout / Séries / Films / Demandés » ;
  - un séparateur ;
  - le bouton rond « Gérer les séries suivies » (`showFollowedShowsManager`).
- Fini le `Wrap` actuel où tous ces éléments s'enchaînent.

**b. Bandeau « Prochaine sortie »**
- Carte de rayon 18, hauteur d'environ 236 px, avec l'image 16:9 en fond.
- Deux voiles dégradés sur l'image : de gauche à droite (background à 96 % jusqu'à 0 % vers 70 % de la largeur) et depuis le bas.
- Contenu à gauche :
  - un eyebrow « PROCHAINE SORTIE · {whyLabel} », avec `whyLabel` en `accentMuted` ;
  - le titre en `AppType.hero` ;
  - une ligne avec l'épisode et son nom ;
  - deux `HeroPill` : « Voir la fiche » (primaire), puis « Lecture » si `ready`, sinon « Revoir l'épisode précédent ». C'est la même logique que `_DisplayHero`.
- À droite : « J-n » (ou « Jour J ») en `AppType.countdown` w300, avec la date longue en dessous.
- L'entrée mise en avant suit la même règle que `CalendarDisplayView._pickHero`. Extrais-la en fonction partagée.
- Le bandeau est masqué quand il n'y a aucune entrée.

**c. Frise de 14 jours, collante**
- `SliverPersistentHeader` épinglé, sous l'en-tête de la coquille, sur un fond dégradé `background`.
- 14 cellules égales. Chacune affiche le jour court (« auj. » pour aujourd'hui), le numéro du jour et jusqu'à 3 points, un par sortie.
- États :
  - aujourd'hui : fond `surfaceElevated` et liseré `focus` à 20 % ;
  - jour sélectionné : fond `textPrimary`, texte `background` ;
  - jour sans sortie : `textMuted` ;
  - un filet entre J+6 et J+7 marque la seconde semaine.
- Comportement :
  - un clic sélectionne le jour et fait défiler la liste jusqu'à lui, ou jusqu'au prochain jour qui a une sortie ;
  - au défilement, le premier jour visible devient le jour sélectionné ;
  - les flèches gauche et droite du clavier changent de jour.

**d. Liste par jour**
- Seuls les jours avec des sorties apparaissent, sur toute la fenêtre chargée.
- Chaque jour est une rangée en deux colonnes :
  - une colonne date de 150 px : un eyebrow « AUJOURD'HUI » ou « DEMAIN » en `accentMuted` (sinon le nom du jour, en `textMuted`), la date « 29 nov. » en w800 et une ligne « {n} sorties · dans {n} jours » ;
  - une grille de cartes 16:9 : 4 colonnes à 1280 px, adaptative avec une largeur minimale d'environ 220 px.
- Une suite de jours vides se résume en une ligne fine : « Lun. 30 · rien de prévu » ou « Mer. 2 au ven. 4 · rien de prévu ».
- Contenu d'une carte :
  - l'image 16:9 de rayon 12 ;
  - en haut à gauche, un badge « Finale », « Reprise » ou « Nouvelle série » quand `episodeType` le justifie, avec la même règle que `CalendarProvider._subtitle` ;
  - un bouton lecture rond si `ready` ;
  - le titre en w800, avec `timeLabel` en `textMuted` aligné à droite ;
  - la ligne « S2 · É9 · Le signal » (ou le libellé du film) ;
  - la `CalendarSourcePill`.
- Au survol : liseré de 1 px blanc à 16 %, la règle des cartes poster (plan 03).
- Au clic : `notifyCalendarEntryTap`.

**e. États**
- Vide : l'`EmptyStateView` existant.
- Chargement : garder le comportement actuel.
- Erreur : afficher `errorMessage` du provider sans vider ce qui est déjà là.

## 4. Vue Mois (refonte de `calendar_month_view.dart`)

- Le même `CalendarDesktopHeader`, avec une capsule « ‹ Aujourd'hui › » (`shiftMonth`, et retour au mois courant).
- La grille de 7 colonnes sur 5 ou 6 lignes **remplit la hauteur disponible** : on abandonne les cases fixes de 82 px. En-têtes « Lun … Dim ».
- Les cases :
  - avec une sortie : l'image de la première sortie en fond, sous un voile ; le numéro en haut à gauche ; une pastille « +n » en haut à droite ; en bas, le titre, un point de couleur pour la source et « S4 · É10 » ;
  - vide : surface unie, numéro en `textMuted` ;
  - hors du mois : transparente, avec un liseré à 4 % ;
  - aujourd'hui : liseré intérieur de 1,5 px en `textPrimary` ;
  - sélectionnée : liseré extérieur de 2 px.
- Supprimer `_MonthSidePanel`. Un clic sur une case ouvre une **bulle** ancrée sous la case :
  - largeur 320 px, rayon 16, fond `surfaceElevated` à 94 %, flou sauf en `LiteMode.isLite` ;
  - elle liste les sorties du jour : vignette 16:9 de 96 px, titre, ligne d'épisode, pastille ;
  - elle se ferme avec Échap ou un clic en dehors.
  - Réutilise le système de panneaux existant (`widgets/global/onyx_menu_route.dart`, `onyx_panel_surface.dart`) s'il convient, plutôt que d'en créer un nouveau.

## 5. Filtres

- Les puces « Tout / Séries / Films / Demandés » filtrent le Programme comme le Mois.
- L'état du filtre vit dans `CalendarProvider`, pour survivre à la bascule entre les deux vues.
- L'Agenda mobile garde ses propres filtres locaux.

## 6. Contraintes

- Uniquement les tokens `AppColors`, `AppType`, `AppMotion`, `AppIcons` et `AppLayout`, aucune couleur littérale. Respecter `LiteMode` (pas de flou) et la réduction des animations (`AppMotion`).
- **i18n :** chaque nouvelle chaîne passe par `tr()`, avec sa traduction EN dans `app/lib/l10n/en.dart`.
- **Accessibilité :** `Semantics` sur la frise, les cases et les cartes ; navigation au clavier (Tab, Entrée, flèches dans la frise).
- **ADR :** `docs/adr/YYYY-MM-DD-<auteur>-calendrier-pc-programme.md`, où l'auteur est la branche courante. Il complète l'ADR UI du 2026-11-27 (mode Programme, retrait de la Semaine, bulle du Mois, nouveaux champs).
- **Tests :**
  - mettre à jour `app/test/calendar_screen_test.dart` : au bureau, le Programme est la vue par défaut ; la bascule vers le Mois fonctionne ; un clic dans la frise sélectionne un jour ; un clic sur une case du Mois ouvre la bulle ;
  - mettre à jour `app/test/calendar_provider_test.dart` : correspondance de `stillUrl`, `episodeName` et `episodeType`, mode par défaut, filtre ;
  - lancer `flutter analyze`, puis `flutter test test/calendar_screen_test.dart test/calendar_provider_test.dart`.
- Après le code : `graphify update .`
- Aucun build ni release. Commit gitmoji sur la branche courante, puis push.

## Fait quand

- À 1280 x 800, l'onglet ressemble à la maquette : bandeau, frise collante et liste par jour, sans case vide.
- Le Mois remplit l'écran, ses cases ont une image et le détail s'ouvre en bulle.
- Mobile et TV sont inchangés.
- Analyse et tests au vert, traductions FR et EN complètes, ADR écrit.
