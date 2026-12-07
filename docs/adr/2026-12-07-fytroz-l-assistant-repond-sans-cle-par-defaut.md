# L'assistant de liste répond sans clé par défaut

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-07 (« C'est pas possible de faire en
  sorte que par défaut ça utilise un modèle ouvert à tout le monde ? » ; « ajoute Pollinations,
  sans aucun réglage ça doit être ça, et sinon on met ce qu'on veut, Groq etc. »). Vérifié par les
  tests du serveur et de l'app, puis **par de vraies demandes à Pollinations** le même jour, après
  un premier essai raté sur l'appareil de l'utilisateur (« Tous les films Marvel dans l'ordre de
  sortie » recevait « Je ne sais que composer des listes de films et de séries »). Ses limites
  viennent de sa documentation (`APIDOCS.md` du dépôt `pollinations/pollinations`) ; ce qui a été
  observé est dit comme tel.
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
4. **La demande entre dans ses bornes** (`Provider.messages`) : 70 titres au plus par proposition
   au lieu de 80 (mesuré : 72 titres font 1 209 jetons sur les 1 500 permis), et 14 000 octets de
   messages, en laissant tomber d'abord les tours les plus anciens, puis les titres déjà dans la
   liste que la consigne cite.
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
9. **La consigne dit d'abord quoi faire, et ne refuse que le hors-sujet** (`systemPrompt`, pour
   tous les services). Elle ouvrait sur « Tu ne fais rien d'autre : à toute autre demande, réponds
   que tu ne sais que composer des listes » : le modèle de Pollinations appliquait ce refus à une
   demande de liste. Le refus est maintenant la dernière règle, « seulement si la demande n'a
   aucun rapport avec des films ou des séries ». Vérifié en vrai : Marvel dans l'ordre de sortie
   (77 titres), le MCU par phase (5 catégories, 36 titres), et une question sans rapport, refusée.
10. **Une réponse coupée garde ses titres entiers** (`cutShort`). À 1 500 jetons Pollinations rend
    `200`, `finish_reason: length` et un objet arrêté au milieu d'un titre : `ParseDraft` referme
    la liste après le dernier titre complet au lieu de répondre « reformulez ». La consigne
    demande aussi au modèle de dire où il s'arrête quand la demande dépasse la borne.

## Conséquences

- Un serveur neuf a un assistant en un geste, sans compte nulle part.
- Les limites sont celles d'une adresse IP : tous les comptes du serveur partagent 100 réponses
  par jour et une toutes les 45 secondes. La page de réglages le dit et renvoie vers un service
  avec clé, qui ne les a pas.
- L'accès libre peut fermer ou changer sans préavis. La demande échoue alors avec sa raison
  (`424`), sans être comptée ; l'administrateur choisit un service avec clé.
- Observé le 2026-12-07 : `POST /openai` accepte un corps sans `model` et sans clé, répond sous la
  forme `choices[0].message.content` en dix secondes environ pour soixante-dix titres, et refuse
  par `402` une demande trop rapprochée de la précédente.
- La qualité dépend du seul modèle que Pollinations sert, qu'on ne choisit pas : « tous les films
  Marvel » mêle le MCU et les autres studios. On précise la demande, ou on passe à un service
  avec clé.
- Une app plus ancienne que le serveur lit `pollinations` comme un service inconnu : sa page de
  réglages montre Groq. Les deux sortent ensemble.
