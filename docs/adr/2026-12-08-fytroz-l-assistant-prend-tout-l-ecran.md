# L'assistant prend tout l'écran

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-08 (« refaire l'interface de la
  conversation avec l'IA pour qu'elle prenne tout l'écran sur PC »). Maquettes publiées, choix
  validé : « sur PC la A, sur tel la A ou C ». Pas encore vu sur un appareil.
- **Date :** 2026-12-08
- **Portée :** `app/lib/widgets/global/assistant/assistant_chat.dart`,
  `app/lib/screens/requests/assistant/recommend_panel.dart`,
  `app/lib/screens/requests/assistant/recommend_results.dart`,
  `app/lib/screens/lists/assistant/list_assistant_host.dart`,
  `app/lib/screens/lists/assistant/list_assistant_panel.dart`,
  `app/lib/screens/search/desktop/desktop_search_sheet.dart`, `app/lib/models/list_assistant.dart`.
- **Remplace :** la décision 10 de l'ADR `2026-12-07-fytroz-un-assistant-compose-une-liste` (volet
  de 440 px à côté de la liste sur grand écran).
- **Complète :** l'ADR `2026-12-07-fytroz-la-recherche-a-un-mode-assistant` (la barre de recherche
  reste le seul champ sur bureau) et l'ADR `2026-12-08-fytroz-l-assistant-attend-son-tour`.

## Contexte

La conversation tenait dans un volet étroit : des réponses longues sur une colonne de 440 px et
des titres en liste, sans affiche. Sur un écran d'ordinateur, la place restait vide autour.

## Décision

1. **Sur grand écran, la « salle obscure » (maquette A).** La conversation occupe toute la
   largeur sur un fond flouté ; le texte se lit dans une colonne centrée de 860 px, les affiches
   s'étalent jusqu'à 1344 px. Les questions sont des bulles à droite, les réponses du texte libre.
2. **Les recommandations sont des affiches.** Une grille de grandes affiches (3 à 6 colonnes,
   image w342) sur grand écran, une rangée qui défile sur téléphone. Un badge dit si le serveur a
   le titre ou s'il est à demander ; toucher l'affiche ouvre sa fiche, comme avant.
3. **L'assistant de liste devient une page plein écran** sur grand écran, ouverte par-dessus la
   liste ; sur téléphone, il reste une feuille de toute la hauteur. Fermer la page garde la
   conversation tant que la liste reste ouverte.
4. **La recherche du bureau garde sa barre.** En mode assistant, la barre de l'en-tête reste le
   champ (« une barre, deux rôles ») et porte le décompte ; la feuille dessous prend la mise en
   page A sur toute sa largeur.
5. **Sur téléphone, le fil (maquettes A et C).** Bulles, affiches en rangée horizontale, champ en
   pilule en bas avec le bouton d'envoi qui devient le décompte.

## Options écartées

- **Deux volets (conversation à gauche, résultats à droite).** Les affiches d'une réponse
  ancienne restent face à une question nouvelle, et la lecture saute d'un côté à l'autre.
- **Garder le volet en l'élargissant.** La liste resterait visible mais à moitié couverte, sans
  rien gagner à la lecture.

## Conséquences

- `OnyxFilterDock` n'est plus utilisé par l'assistant de liste ; `ListAssistantHost.panelWidth`
  disparaît.
- `ListAssistantTitle.largePosterUrl` donne l'affiche w342 pour la grille.
- La rangée du téléphone passe `scrollCacheExtent` (ADR-0088).
- Tests : `app/test/list_assistant_test.dart` (l'assistant de liste s'ouvre en plein écran sur
  grand écran).

## Révision du 2026-12-08 : un fond plein dans la recherche

Vu sur un appareil : dans la recherche du bureau, le voile laissait voir la page d'avant floutée,
et le carrousel de l'accueil changeait les couleurs derrière le texte de la conversation, qui se
lisait mal. En mode assistant, la feuille peint désormais `AppColors.background`, plein. L'affiche
floutée de la première recommandation (décision 1) reste, là où le verre floute.
