# La recherche a un mode assistant

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-07 (« lorsqu'on soit dans la recherche
  il y ait un bouton à droite de la barre qui lance le mode assistant et là ça nous dit qu'on peut
  décrire nos besoins pour avoir les réponses de l'IA »). Vérifié par les tests de l'app et par des
  captures bureau et téléphone. Pas encore vu sur un appareil.
- **Date :** 2026-12-07
- **Portée :** `app/lib/screens/shell/desktop_header_search.dart`,
  `app/lib/screens/search/desktop/desktop_search_sheet.dart`,
  `app/lib/screens/shell/phone_search.dart`,
  `app/lib/screens/search/phone/phone_search_screen.dart`, `app/lib/screens/shell/main_shell.dart`,
  `app/lib/providers/search_provider.dart`, `app/lib/widgets/global/glass_chrome.dart`,
  `app/lib/screens/requests/assistant/recommend_panel.dart`.
- **Complète :** l'ADR `2026-12-07-fytroz-l-assistant-recommande-quoi-regarder` (décision 6 : le
  bouton des Demandes reste ; la recherche devient une seconde entrée vers le même assistant),
  l'ADR-0139 (recherche du bureau) et l'ADR-0145 (recherche du téléphone). Aucun changement côté
  serveur.

## Contexte

L'assistant qui recommande quoi regarder n'était atteignable que par un bouton de l'onglet
Demandes. Il ne s'y trouvait pas : quand on cherche un film, on ouvre la recherche, pas les
Demandes.

## Décision

1. **Une barre, deux rôles.** Recherche ouverte, une étoile à droite du champ la fait passer en
   mode assistant : la même barre devient le champ où l'on écrit sa demande. L'icône de tête, le
   texte d'invite (« Décris ce que tu as envie de regarder ») et la touche d'envoi changent ; il
   n'y a pas de second champ. La même étoile, allumée, ramène à la recherche.
2. **Sous la barre, la conversation.** À la place des résultats : les deux réglages (« Sur le
   serveur uniquement », « Tenir compte de ce que j'ai regardé »), un accueil qui dit ce qu'on peut
   demander avec trois idées à toucher, puis les questions et leurs réponses, et la ligne du quota
   du jour. C'est `RecommendConversation`, extrait de `RecommendPanel` : le volet des Demandes et
   la recherche montrent exactement la même chose.
3. **En mode assistant, la frappe ne cherche pas.** Le texte n'alimente plus `SearchProvider` ; il
   part à l'assistant à la validation, borné à `RecommendSession.maxQuestionLength`, puis le champ
   se vide pour la question suivante.
4. **L'étoile n'existe que si l'assistant répondra.** Mêmes conditions que dans les Demandes : le
   serveur sait recommander et l'administrateur l'a ouvert au compte (`access.available`, relu à
   chaque ouverture de la recherche). Sinon la recherche est exactement celle d'avant.
5. **La conversation survit à la fermeture.** La session vit avec l'en-tête du bureau et avec la
   session de recherche du téléphone : fermer la recherche ou ouvrir une fiche ne l'efface pas. Le
   mode, lui, revient à la recherche à chaque fermeture.
6. **Ni téléviseur, ni recherche native de tvOS.** Décrire une envie demande un clavier ; ces deux
   recherches ne changent pas.

## Options écartées

- **Deviner dans la recherche qu'une phrase est une question.** Une frappe coûterait une demande
  au modèle, sur un quota journalier, et un titre long passerait pour une question.
- **Un bouton qui emmène au volet des Demandes.** On quitte la recherche pour une autre page, et
  c'est justement le chemin qu'on ne trouvait pas.
- **Un second champ sous la barre.** Deux champs de saisie visibles en même temps, dont un qui ne
  sert plus.

## Conséquences

- Sur un serveur sans assistant, ou pour un compte auquel il n'est pas ouvert, rien ne change et
  rien ne l'annonce : c'est à l'administrateur de l'activer dans les réglages.
- `GlassSearchInput` accepte une icône de tête, un bouton de fin et une longueur maximale.
- `main_shell.dart` est à 795 lignes pour un plafond de 800 : la prochaine responsabilité qui y
  entre commence par une extraction.
- Tests : `app/test/search_assistant_test.dart` (étoile absente sans accès, bascule, question
  envoyée et réponse affichée, retour à la recherche, sur bureau et sur téléphone).
