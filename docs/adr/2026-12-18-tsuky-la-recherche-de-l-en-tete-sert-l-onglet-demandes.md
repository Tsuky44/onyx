# Sur le bureau, le champ de l'en-tête fait la recherche de l'onglet Demandes

- **Statut :** accepté. Testé en widget (`requests_header_search_test.dart`). **Pas encore regardé
  dans l'app lancée sous Windows.**
- **Date :** 2026-12-18
- **Portée :** le bureau seulement (en-tête `ShellDesktopHeader`).
  `app/lib/screens/shell/header_page_search.dart` (nouveau), `desktop_header_search.dart`,
  `shell_desktop_header.dart`, `main_shell.dart`, `app/lib/screens/requests/requests_screen.dart`,
  `widgets/requests_header.dart`. Le téléphone et le téléviseur gardent le champ dans la page :
  leur barre n'a pas de champ de recherche (ADR-0142, ADR-0117).
- **Prolonge** l'[ADR-0139](0139-sur-le-bureau-la-recherche-s-ouvre-dans-l-en-tete-sous-un-voile-ctrl-k.md).

## Contexte

Sur l'onglet Demandes, deux champs se suivaient : celui de l'en-tête, qui ouvre la recherche de la
bibliothèque sous un voile (ADR-0139), et celui du catalogue des demandes, juste en dessous.
L'utilisateur n'en voulait qu'un, celui du haut, et qu'il « réagisse comme la barre classique de
demande » : les résultats dans l'onglet, pas dans le voile.

## Décision

- Une page peut confier sa recherche au champ de l'en-tête : `HeaderPageSearch` (le contrôleur du
  texte, le texte d'aide, les rappels de frappe et d'Entrée), inscrit par onglet dans
  `HeaderPageSearches`.
- `DesktopHeaderSearch` reçoit l'onglet affiché. Si cet onglet a inscrit une recherche, le champ
  édite le contrôleur de la page et appelle ses rappels. Il n'ouvre ni voile ni feuille ; Ctrl K
  le focalise, Échap le quitte.
- Le champ garde l'animation d'ouverture de l'ADR-0139 (au centre, élargi, onglets effacés,
  rappel « ‹ Demandes ») tant qu'il a le focus (`SearchProvider.isExpanded`). Il revient à sa
  place en le perdant : Échap, un clic dans la page, ou le rappel, qui retire le focus. La
  recherche tapée reste, avec ses résultats. Sous le voile, un clic ailleurs laisse au contraire
  le focus au champ, comme l'ADR-0139 le veut.
- **Un clic ailleurs atteint enfin la surface des régions de toucher.** Sous Windows, aucun champ
  de l'app ne perdait le focus en cliquant ailleurs : `BackgroundMotionGate` et `CaptionBarPeek`
  enveloppent toute l'app dans un `MouseRegion(opaque: false)`, et un tel `MouseRegion` répond
  « pas touché » à ses parents pour tout clic. La `TapRegionSurface` de `WidgetsApp`, au-dessus,
  ne voyait donc aucun clic, et `onTapOutside` ne partait jamais (relevé dans l'app lancée, sur
  le chemin du test de toucher). Les deux sont désormais translucides
  (`hitTestBehavior: HitTestBehavior.translucent`) : elles suivent toujours l'entrée et la sortie
  de la souris, et rendent à leurs parents le résultat de leurs enfants. Épinglé par
  `tap_outside_reaches_app_test.dart`.
- Une fiche ouverte par-dessus l'onglet (`pageOpen` de la coquille) rend au champ son rôle
  habituel : on cherche alors dans la bibliothèque, comme ailleurs.
- `RequestsScreen` inscrit sa recherche quand l'en-tête du bureau existe (`embedded` hors
  téléviseur) : celle du catalogue dans « Découvrir », le filtre des demandes dans « Mes
  demandes ». Son en-tête ne dessine plus de champ (`RequestsHeader.search` devient facultatif).
- Le contrôleur reste à la page : en revenant sur l'onglet, le champ montre la recherche qu'on y
  avait laissée, et les résultats sont toujours là.

### Écarté

- **Pousser la frappe de l'en-tête dans `MediaRequestsProvider`.** Le filtre de « Mes demandes »
  vit dans la page et non dans le provider ; il aurait fallu deux chemins, et l'en-tête aurait
  connu les Demandes.
- **Retirer aussi le champ sur téléphone et téléviseur.** Leur barre n'a pas de champ de saisie :
  la bulle du téléphone ouvre une page de recherche, la loupe du téléviseur un écran. Sans le
  champ de la page, les Demandes n'auraient plus de recherche.

## Conséquences

- Au repos, le champ garde sa largeur (230 px) : le texte d'aide n'y tient en entier qu'une fois
  le champ ouvert.
- Une autre page pourra s'inscrire de la même façon, sans toucher à l'en-tête.
- Sous Windows, tous les champs de l'app perdent maintenant le focus quand on clique ailleurs,
  comme le veut Flutter sur ordinateur (le renommage d'une section de liste le demandait déjà).
