# L'assistant recommande quoi regarder, depuis les Demandes

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-07 (« pareil avec la même IA dans les
  demandes, avec ce que j'ai vu : propose-moi des films en fonction de ce que j'ai l'habitude de
  regarder, ou : je veux un film comédie, propose-moi des films qui sont sur le serveur »). Vérifié
  par les tests du serveur et de l'app, et par deux vraies demandes au service sans clé (voir
  Conséquences). Pas encore vu sur un appareil.
- **Date :** 2026-12-07
- **Portée :** `server/listassistant/recommend.go`, `server/listassistant/draft.go`,
  `server/handlers/recommend_assistant.go`, `server/models/list_assistant.go`,
  `server/handlers/ping.go`, `server/main.go` ;
  `app/lib/screens/requests/assistant/` (`recommend_session.dart`, `recommend_panel.dart`,
  `recommend_results.dart`, `requests_assistant.dart`), `app/lib/screens/requests/requests_screen.dart`,
  `app/lib/widgets/global/assistant/assistant_chat.dart`, `app/lib/models/list_assistant.dart`,
  `app/lib/services/api/watch_lists.dart`, `app/lib/screens/settings/pages/list_assistant_page.dart`.
- **Amende :** la décision 6 de l'ADR `2026-12-07-fytroz-un-assistant-compose-une-liste` (« Ni
  comptes, ni historique ») : pour une recommandation, et seulement si le compte le laisse coché,
  des titres qu'il a regardés sortent du serveur.

## Contexte

L'assistant de liste sait proposer des titres vérifiés dans TMDB. L'onglet Demandes est l'endroit
où l'on cherche quoi ajouter au serveur ; on y veut la même aide, tournée vers « quoi regarder » :
d'après ses habitudes, ou parmi ce que le serveur a déjà.

## Décision

1. **Le même assistant, une autre consigne.** `POST /api/assistant/recommendations` passe par le
   même service, la même clé, le même interrupteur, les mêmes comptes et la même limite du jour que
   l'assistant de liste (`listAssistantFor`, `listassistant.Usage`). Une seule demande au modèle
   par question. La capacité `assistant_recommendations` dit que le serveur sait le faire ;
   `GET /api/list-assistant` dit toujours s'il est ouvert au compte.
2. **Il recommande, il ne fait rien.** La réponse est une liste de titres (30 au plus, du plus
   recommandé au moins recommandé), chacun retrouvé dans TMDB par le même `Resolver`. Ouvrir une
   fiche ou demander un titre reste un geste de la personne, par les écrans habituels. Pas de
   saisons : une recommandation est un titre entier.
3. **« Sur le serveur » est tenu par le serveur, pas par le modèle.** La consigne cite des titres
   de la bibliothèque (tous quand ils tiennent, 600 au plus, sinon les derniers arrivés, et le
   modèle le sait), mais c'est l'index TMDB de la bibliothèque qui tranche après coup : borné au
   serveur, la réponse ne garde que ce qu'il a et compte le reste (`not_on_server`). La borne vient
   de l'interrupteur de l'app (`server_only`) ou de la demande elle-même (« qui sont sur le
   serveur »), que le modèle signale par `"scope": "server"`.
4. **Les habitudes : des titres, au choix du compte.** Avec `use_history`, la consigne cite les 40
   derniers films terminés et séries dont un épisode a été terminé, du plus récent au plus ancien.
   Des titres seuls : ni dates, ni positions, ni nom de compte. L'app le montre par un interrupteur
   « Tenir compte de ce que j'ai regardé », coché par défaut puisque c'est la demande d'origine,
   avec la phrase qui dit ce qui est joint. Décoché, rien du compte ne sort du serveur, et la
   consigne dit au modèle qu'il ne connaît pas ses goûts.
5. **Le budget du service sans clé commande.** Quand la consigne dépasse ce que le service accepte,
   les titres de la bibliothèque tombent par moitié (ils ne sont alors plus « tous »), puis ceux
   que le compte a regardés (`Provider.fit`, partagé avec l'assistant de liste).
6. **Dans l'app, un bouton à côté de la recherche des Demandes.** Il n'existe que si le serveur
   recommande et que l'assistant est ouvert au compte ; jamais sur un téléviseur (il faut un
   clavier). Le volet se pose à droite du catalogue sur grand écran, à la place de celui des
   filtres (un seul à la fois, même `OnyxFilterDock`), et en feuille sur téléphone. La
   conversation vit dans l'écran : fermer le volet ou ouvrir un titre ne l'efface pas.
7. **Les pièces de conversation sont communes.** La bulle d'une demande, l'attente, l'échec qui se
   retente et le champ de saisie quittent le volet de liste pour
   `widgets/global/assistant/assistant_chat.dart`, que les deux volets utilisent.

## Options écartées

- **Laisser le modèle seul décider de ce qui est « sur le serveur ».** Il ne connaît qu'un
  extrait de la bibliothèque et peut se tromper d'un titre voisin : la borne serait fausse une
  fois sur dix. Le filtre après TMDB est exact.
- **Envoyer toute la progression (dates, épisodes, durées).** Rien de cela n'aide à cerner des
  goûts, et c'est plus de données du compte chez un tiers. Des titres suffisent.
- **Une limite du jour à part.** Deux compteurs pour le même quota d'administrateur ne protègent
  rien de plus et se règlent deux fois.
- **Demander directement depuis le volet.** Une série se demande par saisons, et un film demandé
  par erreur se télécharge : la fiche de demande garde ce geste.

## Conséquences

- Avec l'historique coché, des titres regardés par le compte partent chez le fournisseur d'IA
  choisi par l'administrateur. La page de réglages le dit désormais (« Ce qui sort du serveur »),
  et le volet le dit à chaque compte.
- Une bibliothèque de plus de 600 titres n'est citée qu'en partie : borné au serveur, le modèle
  propose des œuvres connues et le serveur garde celles qu'il a. La réponse peut alors être courte,
  voire vide ; l'app le dit et invite à demander sans se limiter au serveur.
- Les recommandations comptent dans la même limite du jour que les listes.
- Vérifié auprès du service sans clé : « je veux un film comédie propose moi des films qui sont
  sur le serveur » (bibliothèque de 12 titres) rend `scope: server` et 5 comédies toutes prises
  dans la bibliothèque ; « propose moi des films en fonction de ce que j'ai l'habitude de
  regarder » rend 10 films cohérents avec les titres regardés fournis, aucun déjà vu.

## Révision du 2026-12-08 : le serveur écarte ce qui a été vu

Le modèle proposait des séries déjà vues (« Bodyguard », « The Night Agent », « Le Jeu de la
dame ») malgré la consigne : il ne voit que les 40 derniers titres, et passe outre. Le serveur
écarte désormais de la réponse tout titre du serveur que le compte a terminé (un film) ou dont il a
terminé un épisode (une série), sur tout l'historique, que l'historique soit joint ou non : rien ne
sort du serveur pour cela. `already_seen` compte les titres écartés, et l'app le dit sous les
affiches. Un titre absent du serveur n'est pas filtré : le serveur ne sait pas s'il a été vu
ailleurs.

## Révision du 2026-12-09 : le modèle ne repart plus de ce qui a été vu

Vu sur un appareil : « une série que je n'ai jamais regardée » rendait deux fois « Tu as déjà vu
tout ce que j'ai trouvé ». Trois causes, trois corrections :

- La liste du serveur donnée au modèle citait aussi ce qui avait été vu, et la consigne lui dit d'en
  partir : elle ne cite plus que les titres que le compte n'a pas vus (comparés par identifiant
  TMDB, une autre copie d'un titre vu compte comme vue).
- Le tour renvoyé au modèle (`context`) citait toute sa proposition, titres écartés compris, et la
  consigne lui dit de « redonner la proposition entière » : il ne cite plus que ce que la personne a
  reçu.
- Quand tout est écarté, le serveur relance le modèle une fois en nommant les titres vus, dans la
  même demande du jour. `already_seen` compte chaque titre vu une fois.
