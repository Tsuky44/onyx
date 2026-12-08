# L'assistant quitte l'onglet Demandes

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-08 (retirer le bouton assistant à
  droite de « Rechercher dans les demandes… » ; l'assistant reste dans la recherche globale et dans
  les listes). Vérifié par les tests de l'app. Pas encore vu sur un appareil.
- **Date :** 2026-12-08
- **Portée :** `app/lib/screens/requests/requests_screen.dart`,
  `app/lib/screens/requests/assistant/requests_assistant.dart`,
  `app/lib/screens/requests/assistant/recommend_panel.dart`,
  `app/lib/screens/settings/pages/list_assistant_page.dart`, `app/lib/l10n/en.dart`.
- **Amende :** la décision 6 de l'ADR `2026-12-07-fytroz-l-assistant-recommande-quoi-regarder`
  (« Dans l'app, un bouton à côté de la recherche des Demandes »).

## Contexte

La recommandation a d'abord eu son bouton dans l'onglet Demandes, avec un volet à droite du
catalogue et une feuille sur téléphone. Le lendemain, la recherche globale a reçu un mode
assistant (ADR `2026-12-07-fytroz-la-recherche-a-un-mode-assistant`) qui pose la même
conversation sous sa barre. Deux portes pour la même chose, dont une collée à une recherche
qui ne cherche que dans les demandes : l'utilisateur garde celle de la recherche.

## Décision

1. **L'onglet Demandes n'a plus d'assistant.** Ni bouton, ni volet, ni feuille ; il ne demande
   plus au serveur si l'assistant est ouvert au compte. Le volet latéral redevient celui des
   seuls filtres, comme avant la recommandation.
2. **Ce qui ne servait qu'à cet onglet part avec lui** : `RecommendPanel` (son en-tête et son
   champ), `RequestsAssistant.panel`, `RequestsAssistant.showSheet` et
   `RequestsAssistantButton`. `RecommendConversation`, que la recherche pose, garde le reste ;
   `quotaLine` passe chez elle. `RequestsAssistant.open` reste : c'est ce que fait un titre
   recommandé ouvert depuis la recherche.
3. **Le serveur ne change pas.** La route `/api/assistant/recommendations`, la limite et les
   comptes autorisés sont ceux que la recherche utilise.

## Conséquences

- Le réglage « Activer l'assistant de liste » dit désormais que le bouton apparaît « dans les
  listes et dans la recherche ».
- Un test épingle l'absence du bouton dans l'onglet, sur grand écran et sur téléphone.
