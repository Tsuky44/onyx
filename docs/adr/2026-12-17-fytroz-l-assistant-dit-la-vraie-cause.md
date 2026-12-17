# L'assistant dit la vraie cause de chaque échec

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-17 (Gemini « En service » mais muet,
  Pollinations « Modèle refusé » alors que son test réussit, impossible d'ajouter un service, et
  des messages qui disent « réseau » quand ce n'en est pas). Vérifié par les tests du serveur ;
  pas encore par de vraies demandes aux services.
- **Date :** 2026-12-17
- **Portée :** `server/listassistant/failure.go`, `server/listassistant/provider.go`,
  `server/listassistant/chain.go`, `server/listassistant/repair.go`,
  `server/handlers/list_assistant_failure.go`, `server/handlers/settings_list_assistant.go`,
  `server/handlers/list_assistant_chain.go`, `server/models/list_assistant.go` ; dans l'app,
  `models/list_assistant.dart`, `models/list_assistant_services.dart` et les widgets
  `list_assistant_service_editor.dart` et `list_assistant_service_parts.dart`.
- **Amende** l'ADR `2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services` (raisons de repos,
  délai d'un service, réponse quand tous se reposent) et l'ADR
  `2026-12-07-fytroz-un-assistant-compose-une-liste` (« Enregistrer » teste d'abord).

## Contexte

Constaté le 2026-12-17 sur l'instance (image `v1.3.2`, même code de l'assistant que le dépôt hors
b0f47a05, qui ne touche que la consigne des recommandations) :

1. **Gemini.** Le journal dit `TestListAssistant: listassistant: POST /chat/completions: context
   deadline exceeded`, deux fois. Le test laissait 25 s à la liste des modèles puis à « Réponds
   OK » ; `gemini-4-hydrogen` réfléchit avant d'écrire, sans pouvoir s'en passer (Gemini 3 et 4,
   d'après la documentation de Google), et n'avait pas fini. Google, lui, comptait la demande
   comme réussie. Tout ce qui n'était ni clé, ni quota, ni modèle tombait dans le cas par défaut :
   « Le serveur ne joint pas ce fournisseur : vérifiez que le conteneur a accès à Internet ».
2. **Pollinations.** Un 400 dont le corps contenait le mot « model » se lisait « modèle retiré ».
   Pollinations ne laisse pas choisir de modèle, et ses erreurs citent le leur : la vraie demande
   (une consigne de plusieurs kilo-octets avec la bibliothèque) était refusée, le service passait
   « Modèle refusé » pour 15 minutes, et le test (un mot) réussissait. La cause exacte du refus
   n'est pas dans le journal : rien n'y était écrit pour ce cas.
3. **Le chat** ne disait que l'échec du dernier service de la chaîne : Gemini trop lent, puis
   Pollinations refusé, donnaient « Le modèle de l'assistant n'est plus disponible ».
4. **Ajouter un service** : « Enregistrer » teste d'abord et n'enregistre rien si le test échoue.
   Une clé valide avec un modèle lent ne pouvait donc pas s'enregistrer.

## Décision

1. **Un type d'échec, une cause par sorte.** `listassistant.Failure` garde la sorte, la requête,
   le code HTTP et le message du fournisseur (lu sous ses formes connues, sur une ligne, 200
   caractères au plus, la clé retirée). Nouvelles sortes : `ErrTimeout` (notre délai, un 408 ou un
   504), `ErrNetwork` (DNS, connexion, TLS), `ErrDown` (5xx), `ErrRejected` (la demande refusée
   pour une autre raison). `Cause` les nomme d'un mot pour l'app, `Describe` donne le détail.
2. **Le modèle n'est en cause que si le fournisseur le dit.** Un 404 ou un 400 qui parle d'un
   modèle inconnu, retiré ou non servi ; jamais chez un service sans clé, qui n'en laisse pas
   choisir. Un 400 « API key » est la clé. Un 200 illisible, sans choix ou vide (`finish_reason`)
   est une réponse illisible, et un 200 d'OpenRouter qui porte une erreur se lit avec son code.
3. **Gemini réfléchit peu.** Il reçoit `reasoning_effort: "low"`, accepté par les 2.5, 3 et 4 ;
   un modèle qui le refuse (400) reçoit la demande sans lui, comme pour le mode JSON.
   Il ne reçoit plus de `temperature` : Google la déclare obsolète pour les Gemini 3.5 à 3.8 Flash
   et tous les Gemini 4 (« Remove these parameters from all requests »), et ses guides des
   Gemini 3 voyaient un modèle sous 1.0 boucler. Avec nos 0.2, `gemini-3.8-flash` n'avait pas fini
   « Réponds OK » en 50 s, sur un réseau qui joint Google en 50 ms. Sa réponse est bornée à
   4 096 jetons (`max_tokens`, réflexion comprise) : un modèle qui boucle s'arrête sur une réponse
   coupée, nommée comme telle, au lieu d'écrire jusqu'au délai. Un délai dépassé dit enfin où en
   était le fournisseur : rien reçu (`no response after 48 s`) ou une réponse commencée.
4. **Un modèle surchargé se réessaie une fois.** Une fois le correctif en service, Gemini a
   répondu `HTTP 503 · This model is currently experiencing high demand` pour
   `gemini-4-hydrogen`. Google dit ces pics passagers et conseille de réessayer un 5xx : un
   service avec clé reçoit un second essai après 3 s, pas un service sans clé (chaque requête lui
   compte). Deux 503 de suite restent une panne, et le message du test propose un autre modèle.
5. **Des délais qui laissent répondre.** 50 s pour le test (l'app en attend 60), 40 s par service
   dans la chaîne (75 s pour la demande entière).
6. **Chaque service essayé est dit.** La chaîne rend un `ChainError` qui garde l'échec de chacun et
   se lit comme le dernier (`errors.Is`). Le chat répond « L'assistant n'a pas pu répondre.
   Google Gemini : pas de réponse dans le délai (HTTP 504 · …) ; Pollinations : demande refusée
   (HTTP 400 · …). », suivi de « Réessayez dans un instant » ou, pour une clé ou un modèle, « Un
   administrateur doit revoir ses services ». Chaque échec part aussi dans le journal
   (`list assistant: <service> (<modèle>): …`). Quand tous se reposent pour une autre raison que
   le quota ou l'espacement, la réponse dit cette raison au lieu de « quota atteint ».
7. **L'état garde le dernier échec.** `Health` retient le dernier échec de chaque service jusqu'à
   sa prochaine réponse ; l'état (`last_error`, `last_error_detail`, `last_error_at`) le montre
   sous le service. Deux raisons de repos s'ajoutent : `timeout` et `down` (une minute, comme
   `unreachable`). Une demande refusée ou une réponse illisible ne mettent pas au repos.
8. **Enregistrer malgré un échec qui ne tient pas aux réglages.** Le test rend `saveable` quand la
   clé est acceptée (liste des modèles lue) et que l'échec est la lenteur, une panne, le quota, un
   refus de la demande ou une réponse illisible. L'app enregistre alors, et le bandeau garde
   l'erreur.

## Conséquences

- Une app plus ancienne lit les nouvelles raisons du test comme `unreachable` et affiche le
  message du serveur, qui dit la vraie cause ; ses pastilles d'état lisent `timeout` et `down`
  comme « Injoignable ».
- Le message d'erreur du chat contient du texte du fournisseur, en anglais le plus souvent. C'est
  voulu : il se recopie pour chercher la cause chez lui.
- Le dernier échec vit en mémoire et disparaît au redémarrage, comme l'état des repos.
- Pollinations peut encore refuser la consigne des recommandations ; la cause se lira désormais
  sous le service et dans le journal, de quoi décider (consigne plus courte, autre service).
