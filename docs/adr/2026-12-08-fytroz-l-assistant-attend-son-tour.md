# L'assistant attend son tour

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-08 (décompte en secondes avec une
  petite animation, puis envoi automatique ; maquette validée : « décompte 2 mais il faut pouvoir
  modifier le message »). Vérifié par les tests du serveur et de l'app. Pas encore vu sur un
  appareil.
- **Date :** 2026-12-08
- **Portée :** `server/handlers/list_assistant.go`,
  `app/lib/widgets/global/assistant/assistant_wait.dart`,
  `app/lib/widgets/global/assistant/assistant_countdown.dart`,
  `app/lib/widgets/global/assistant/assistant_chat.dart`,
  `app/lib/screens/requests/assistant/recommend_session.dart`,
  `app/lib/screens/lists/assistant/list_assistant_session.dart`,
  `app/lib/screens/shell/desktop_header_search.dart`, `app/lib/screens/shell/phone_search.dart`.
- **Complète :** l'ADR `2026-12-07-fytroz-l-assistant-repond-sans-cle-par-defaut` (le service sans
  clé ne répond qu'une fois toutes les 45 secondes pour tout le serveur) et l'ADR
  `2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services` (l'attente ne concerne que le cas où
  la chaîne finit sur le service sans clé).

## Contexte

Le service sans clé espace ses réponses. Une question posée trop tôt échouait avec « Réessayez
dans 31 secondes » : il fallait attendre en regardant l'horloge, puis retaper ou renvoyer la
demande. Le serveur connaissait pourtant le délai exact.

## Décision

1. **Le serveur donne le délai en nombre.** Le refus d'un espacement court (au plus 2 minutes)
   garde son statut 424 et sa phrase, et ajoute `retry_after` (secondes, arrondi au-dessus) dans le
   JSON et l'en-tête `Retry-After`. Une app plus ancienne lit la phrase, comme avant. La limite du
   jour reste un échec : faire attendre une heure n'a pas de sens.
2. **L'app ne montre pas d'erreur : la demande attend.** `AssistantWait` garde le texte, décompte
   une seconde par tic et, à zéro, renvoie la demande seule. Le décompte avance par tic plutôt que
   d'après l'horloge : une app mise en veille l'envoie en retard, jamais trop tôt.
3. **Le bouton d'envoi devient le décompte** (variante 2 de la maquette) : un anneau qui se vide
   et les secondes qui défilent au milieu. Sous « réduire les animations », l'anneau saute d'une
   seconde à l'autre au lieu de glisser.
4. **Le message reste modifiable.** La demande en attente revient dans le champ ;
   `AssistantDraftSync` fait de chaque retouche ce qui partira. Le champ se vide quand elle part ;
   vidé à la main, il n'envoie plus rien.
5. **Annuler garde le texte.** Toucher l'anneau, ou « Annuler » dans la ligne d'attente de la
   conversation, arrête l'envoi automatique sans effacer le champ. Fermer la recherche ou changer
   de mode annule aussi : le champ est vidé de toute façon.
6. **Une seule demande attend.** Pendant l'attente, Entrée et le bouton n'envoient pas une seconde
   demande : elle irait au même refus.

## Options écartées

- **Faire attendre le serveur avant d'appeler le service.** La requête HTTP resterait ouverte 45
  secondes, au-delà du délai de l'app, sans rien montrer.
- **Une file côté serveur.** Plusieurs comptes attendraient l'un derrière l'autre sans savoir
  combien de temps ; la conversation de chacun est dans son app.
- **Lire le délai dans la phrase.** Elle est traduite : le nombre se lit mieux à part.

## Conséquences

- `AssistantComposer` demande une `AssistantWait`.
- Le minuteur de `AssistantWait` n'est pas dans un `State` : `no_offscreen_polling_test` ne le
  vise pas, et il s'arrête de lui-même à la fin du décompte.
- Tests : `app/test/assistant_wait_test.dart` (délai lu dans `retry_after`, décompte, retouche,
  annulation, envoi automatique dans la conversation), et la vérification de `retry_after` dans
  `server/handlers/list_assistant_test.go`.
