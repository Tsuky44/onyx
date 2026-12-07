# L'assistant de liste répond sans clé par défaut

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-07 (« C'est pas possible de faire en
  sorte que par défaut ça utilise un modèle ouvert à tout le monde ? » ; « ajoute Pollinations,
  sans aucun réglage ça doit être ça, et sinon on met ce qu'on veut, Groq etc. »). Vérifié par les
  tests du serveur et de l'app. **Pollinations n'a jamais été appelé** : son hôte n'est pas
  joignable depuis l'atelier. Tout ce qui suit sur son API vient de sa documentation
  (`APIDOCS.md` du dépôt `pollinations/pollinations`, lue le 2026-12-07), pas d'une réponse
  observée.
- **Date :** 2026-12-07
- **Portée :** `server/listassistant/provider.go`, `server/listassistant/draft.go`,
  `server/config/list_assistant.go`, `server/handlers/list_assistant.go`,
  `server/handlers/settings_list_assistant.go` ; `app/lib/models/list_assistant.dart`,
  `app/lib/screens/settings/pages/list_assistant_page.dart`.
- **Amende** l'ADR `2026-12-07-fytroz-un-assistant-compose-une-liste` (décision 1 : Groq n'est
  plus le service par défaut ; conséquence « un serveur sans clé n'a pas d'assistant »).

## Contexte

L'assistant demandait une clé d'API : créer un compte chez Groq, Google ou OpenRouter, copier la
clé, la coller. L'utilisateur veut qu'il marche sans rien régler, et garder le choix d'un service
avec clé.

Un seul service public répond sans clé ni compte : l'API « classique » de Pollinations. Sa
documentation annonce, par adresse IP : une réponse à la fois, 45 secondes au moins entre deux,
100 réponses par jour, 16 000 caractères par demande, 1 500 jetons par réponse, un seul modèle,
« best effort » sans garantie. Au-delà : `402` avec `Retry-After`.

## Décision

1. **Pollinations est le service d'un serveur qui n'a rien choisi** (`listassistant.DefaultProvider`).
   Il n'a ni clé ni modèle à enregistrer : `config.ListAssistant.Ready` ne demande une clé et un
   modèle qu'aux services qui en veulent. Régler l'assistant se réduit à l'allumer.
2. **L'interrupteur reste éteint par défaut.** Allumer l'assistant envoie des noms de listes et des
   titres à un tiers : c'est à l'administrateur de le décider, pas à une mise à jour. Contredit
   une lecture stricte de « sans aucun réglage » ; signalé à l'utilisateur.
3. **Un service sans clé ne reçoit que les messages.** Ni en-tête `Authorization` (même si une clé
   traîne dans les réglages), ni `model`, ni `temperature` (ignorée d'après sa doc), ni
   `response_format` : chaque requête lui compte, rien de ce qui pourrait la faire refuser ne
   part. La consigne demande le JSON et `ParseDraft` tolère ce qui l'entoure.
4. **La demande entre dans ses bornes** (`Provider.messages`) : 40 titres au plus par proposition
   au lieu de 80 (une réponse coupée à 1 500 jetons ne se lit pas), et 14 000 octets de messages,
   en laissant tomber d'abord les tours les plus anciens, puis les titres déjà dans la liste que
   la consigne cite.
5. **Ses refus sont nommés.** `402` ou `429` deviennent `ErrQuota`, avec le délai de
   `Retry-After` (`QuotaError`) : l'app lit « Réessayez dans N secondes » pour l'espacement, « a
   atteint sa limite pour ce serveur » au-delà de deux minutes. `401` ou `403` deviennent
   `ErrNeedsKey` (« ce service ne répond plus sans clé »), pas « clé refusée ».
6. **Le serveur n'espace pas lui-même les demandes.** La limite appartient à Pollinations et peut
   changer : c'est sa réponse qui fait foi, pas une copie de ses chiffres dans une minuterie.
7. **« Enregistrer » ne teste pas un service sans clé.** Il n'y a rien à vérifier avant d'écrire,
   et un test consomme une des cent réponses du jour et bloque la suivante 45 secondes.
   « Tester » reste un geste à part : une seule demande, sans liste de modèles.
8. **Une clé donnée à un service sans clé n'est pas gardée** (`applyListAssistant`).

## Conséquences

- Un serveur neuf a un assistant en un geste, sans compte nulle part.
- Les limites sont celles d'une adresse IP : tous les comptes du serveur partagent 100 réponses
  par jour et une toutes les 45 secondes. La page de réglages le dit et renvoie vers un service
  avec clé, qui ne les a pas.
- L'accès libre peut fermer ou changer sans préavis. La demande échoue alors avec sa raison
  (`424`), sans être comptée ; l'administrateur choisit un service avec clé.
- Trois hypothèses ne sont pas vérifiées tant qu'un vrai serveur n'a pas appelé Pollinations :
  que `POST /openai` accepte un corps sans `model`, que sa réponse a la forme
  `choices[0].message.content`, et que 40 titres tiennent dans 1 500 jetons. « Tester » dans les
  réglages lève les deux premières.
- Une app plus ancienne que le serveur lit `pollinations` comme un service inconnu : sa page de
  réglages montre Groq. Les deux sortent ensemble.
