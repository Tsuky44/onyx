# Un assistant compose une liste, et on y ajoute des titres sans la quitter

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-07 (« pour build une liste ça serait
  possible d'implémenter une IA, un truc gratuit, juste pour dire par exemple : je veux faire une
  liste de tous les films Marvel dans l'ordre » ; « un genre de chat dans une liste et uniquement
  dans une liste » ; « il faudrait aussi que dans une liste on puisse ajouter des films ou séries
  direct depuis la liste » ; « je veux un truc indépendant de mon serveur, avec quota ça dérange
  pas, facile à setup »), sur maquettes validées. Vérifié par les tests du serveur et de l'app ;
  **aucun service d'IA réel n'a été appelé** (leurs hôtes ne sont pas joignables depuis l'atelier),
  et **pas encore vu sur un appareil**.
- **Date :** 2026-12-07
- **Portée :** `server/listassistant/` (nouveau), `server/config/list_assistant.go` (nouveau),
  `server/handlers/list_assistant.go`, `server/handlers/settings_list_assistant.go`,
  `server/handlers/watch_list_batch.go`, `server/watchlists/batch.go` (nouveaux),
  `server/database/migrations.go` (migration 39), `contract/list_assistant*.json`,
  `contract/watch_list_batch.json` ; `app/lib/screens/lists/assistant/`,
  `app/lib/screens/lists/add/` (nouveaux), `app/lib/screens/settings/pages/list_assistant_page.dart`
  (nouveau), `app/lib/models/list_assistant.dart` (nouveau),
  `app/lib/providers/watch_lists_provider.dart`, `app/lib/services/api/watch_lists.dart`.
- **Complète** l'ADR-0070 (listes de lecture), l'ADR-0127 (qui remplit une liste) et l'ADR
  `2026-12-06-fytroz-les-listes-se-rangent-par-categories`.

## Contexte

Remplir une liste voulait dire ouvrir chaque fiche et toucher son signet. Une saga de vingt films
demandait vingt allers-retours, puis de créer les catégories et d'y ranger chaque titre. Rien ne
partait de la liste elle-même.

L'utilisateur veut décrire la liste en une phrase. Il ne veut ni payer, ni faire tourner un modèle
sur son serveur (un NAS), ni un réglage compliqué.

## Décision

1. **Le modèle tourne chez un service tiers, avec la clé de l'administrateur.** Trois services au
   choix, tous au format « chat completions » d'OpenAI, donc un seul client
   (`listassistant.Client`) : Groq (par défaut), Google Gemini, OpenRouter. **Amendé le jour
   même** par l'ADR `2026-12-07-fytroz-l-assistant-repond-sans-cle-par-defaut` : le service par
   défaut est Pollinations, sans clé. Pas de modèle local :
   l'utilisateur l'a écarté, et un NAS ne le porterait pas. Pas de SDK : une requête HTTP par
   `httpx`, comme les autres appels sortants.
2. **Le nom du modèle n'est pas une constante.** Les services retirent leurs modèles sans prévenir
   l'app. « Tester » lit la liste que le service sert avec la clé, et le serveur en retient un
   d'après une préférence par service (`Provider.PickModel`), ou garde celui déjà enregistré s'il
   est encore servi. L'administrateur peut en choisir un autre dans la liste.
3. **L'assistant propose, il n'écrit rien.** `POST /api/lists/:id/assistant` rend des titres ; la
   liste ne change que par `POST /api/lists/:id/batch`, que l'app appelle avec les seuls titres
   cochés. Une réponse mal comprise ne coûte donc rien, et l'ajout se défait d'un geste
   (`/batch/undo` retire exactement ce que l'ajout a créé, catégories vides comprises).
4. **Aucun titre n'est proposé sans avoir été retrouvé dans TMDB.** Le modèle ne rend que des
   titres, années et types ; le serveur cherche chacun (`listassistant.Resolver`), garde ceux
   qu'il trouve, compte les autres (`unresolved`). Un modèle qui invente un film ne peut pas le
   faire entrer dans une liste. Le serveur dit aussi lesquels il possède (`media_id`) et lesquels
   sont déjà dans la liste (`in_list`).
5. **Il ne travaille que sur une liste.** La route est sous la liste, le compte doit pouvoir la
   remplir (ADR-0127), et la consigne du modèle ne parle que de composer cette liste. Ce n'est pas
   un chat général : pas de bouton ailleurs.
6. **Ce qui sort du serveur est borné et dit.** La conversation, le nom de la liste, ses
   catégories et ses titres. Ni comptes, ni historique, ni chemins de fichiers. La clé ne voyage
   que dans l'en-tête `Authorization`, n'est jamais renvoyée par `/api/settings` (seulement
   `…_api_key_set` et un indice) ni écrite dans un journal, et changer de service l'efface : la
   clé d'un service n'est jamais envoyée à un autre.
7. **Une limite par personne et par jour** (`list_assistant_usage`, 20 par défaut, 1 à 500). Le
   quota gratuit est celui de l'administrateur : un compte ne doit pas pouvoir le vider. Une
   demande que le service refuse est rendue au compte.
8. **L'administrateur choisit qui l'ouvre** : tout le monde (par défaut), les administrateurs, ou
   des personnes choisies. Un administrateur l'ouvre toujours.
9. **« Ajouter » est un panneau de la liste**, sans l'assistant et sans capacité nouvelle : il
   cherche sur le serveur à chaque frappe et dans le catalogue des demandes après une pause, comme
   la recherche de l'app (ADR-0129), ajoute par les routes existantes et reste ouvert. La coche
   d'un titre ajouté là le retire.
10. **L'assistant se pose à côté de la liste** sur grand écran (volet de 440 px, la liste reste
    visible et cliquable), en feuille de toute la hauteur sur téléphone. Le volet réutilise
    `OnyxFilterDock`, qui gagne une largeur réglable. La conversation vit dans
    `ListAssistantHost` : fermer le volet ne l'efface pas tant que la liste reste ouverte.
11. **Un téléviseur n'a ni « Ajouter » ni « Assistant ».** Les deux demandent un clavier ; on
    remplit une liste ailleurs et on la lit sur le téléviseur.
12. **« Demander les absents » ne demande que les films.** Une série se demande depuis sa fiche,
    où l'on choisit ses saisons : le serveur ne sait pas ce que chaque compagnon de demandes fait
    d'une série sans saisons.

## Conséquences

- Un serveur où l'assistant est éteint garde tout le reste : « Ajouter » marche, « Assistant »
  n'apparaît pas. (Depuis l'ADR `…-l-assistant-repond-sans-cle-par-defaut`, l'allumer suffit : il
  n'y a plus de clé à coller.)
- Le quota gratuit d'un service peut s'épuiser ou sa clé être révoquée : la demande échoue avec la
  raison (`424`), sans être comptée, et l'administrateur le voit par « Tester ».
- Les conditions de Google réservent aux offres payantes une app ouverte à d'autres personnes dans
  l'EEE, en Suisse et au Royaume-Uni : la page de réglages le dit, et Groq est le choix par
  défaut.
- La qualité de l'ordre (« dans l'ordre de sortie ») dépend du modèle. Les titres sont vérifiés,
  leur ordre ne l'est pas : on le corrige en rangeant la liste (ADR du 2026-12-06).
- Un nouveau service compatible « chat completions » s'ajoute par une entrée dans
  `listassistant/provider.go` et une valeur dans l'app.
- L'app demande au serveur si l'assistant lui est ouvert (`GET /api/list-assistant`) avec ses
  listes, **et à l'ouverture de chaque liste tant qu'il ne l'est pas**, et après chaque réglage de
  la page d'administration. Au départ elle ne le demandait qu'avec les listes, donc au lancement :
  allumé ensuite, l'assistant manquait dans les listes déjà là et n'apparaissait qu'en en créant
  une (vu sur l'appareil le 2026-12-07).
