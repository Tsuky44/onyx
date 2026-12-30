# Les idées du soir en panorama

- **Statut :** accepté. Maquette « Panorama » choisie par l'utilisateur le 2026-12-28 parmi quatre
  (`design-plans/onyx-idee-du-soir-maquettes.html`). Écrit sans Flutter sur le poste : **ni compilé, ni
  testé, ni vu dans l'app lancée** à cette date.
- **Date :** 2026-12-28
- **Portée :** `app/lib/screens/home/home_tonight_card.dart`, `app/lib/screens/home/tonight/`,
  `AppMotion.unfold`, `HeroPlayButton.focusNode`.
- **Prolonge** l'ADR 2026-12-25-fytroz-une-idee-pour-ce-soir : les idées ne changent pas, leur dessin si.

## Contexte

Trois cartes grises identiques, une petite affiche et trois boutons chacune : neuf boutons côte à côte, et
rien qui donne envie. L'utilisateur voulait « de belles animations et un truc design ».

## Décision

1. **Grand écran et téléviseur : un accordéon.** Une idée ouverte, avec son décor, son texte et ses
   boutons ; les autres repliées en bandes avec leur titre. Survoler une bande, la toucher ou y amener la
   télécommande l'ouvre.
2. **Téléphone : de grandes cartes à faire glisser.** Le décor glisse moins vite que sa carte.
3. **Le décor est l'image large du titre**, prise dans sa fiche (`MediaDetailsCache`). Le serveur n'envoie
   que l'affiche avec une idée ; la fiche est déjà gardée six heures par le serveur et vingt minutes par
   l'app, et la page du titre s'ouvre ensuite sans attendre. Sans image large, l'affiche.
4. **« Autre idée » balaie l'image**, un trait de lumière devant, une fois la nouvelle décodée. Le texte monte
   ligne par ligne. « Déjà vu » dessine une coche.
5. **La télécommande arrive toujours sur « Regarder ».** Un panneau replié est une seule cible, qui s'ouvre et
   passe le focus. Les boutons des panneaux repliés sont hors du parcours.
   Venue d'une autre rangée, elle rejoint l'idée déjà ouverte, quelle que soit la bande atteinte (révisé le
   2026-12-28) : une bande est plus haute que « Regarder », donc plus proche, et descendre d'une affiche de
   droite changeait d'idée. C'est l'accordéon qui en décide (`TonightAccordion._reach`), pour les deux systèmes
   de navigation.
6. **Le décor ne respire pas au téléviseur** (comme le bandeau, ADR-0154), ni en mode léger, ni sous « réduire
   les animations », où les panneaux changent d'un coup et l'image en fondu.
7. **Un très grand écran élargit les bandes, pas le panneau ouvert** (ajout du 2026-12-29). Sur une fenêtre
   de 3 800 px, le panneau ouvert faisait 7,6:1 et ne montrait qu'une tranche floue de l'image. Il s'arrête
   maintenant à 2,8 fois sa hauteur, sauf si une bande dépassait alors 60 % de sa largeur. L'accordéon
   monte avec la fenêtre, de 440 à 640 px, et l'image passe à sa taille d'origine au-delà de 1 280 px.

## Écarté

- **Ajouter l'image large à `/api/tonight`** : une colonne de plus et des fiches TMDB à relire pour tous les
  titres, alors que l'app a déjà le chemin.
- **Ne monter que le contenu du panneau ouvert** : le focus aurait à attendre des boutons qui n'existent
  pas encore, et l'état d'une recherche se perdrait en changeant de panneau.

## Conséquences

- L'accueil demande jusqu'à trois fiches de plus à la première ouverture.
- Le contenu est mis en page à la taille ouverte et coupé par le bord : seul le cadre change pendant
  l'animation.
- Épinglé par `app/test/home_tonight_test.dart` : les largeurs, le survol, le toucher, le glisser, la
  télécommande sous les deux systèmes de navigation, le texte agrandi.

## À vérifier dans l'app

| Quoi | Pourquoi ici seulement |
| --- | --- |
| La fluidité de l'ouverture sur Apple TV et Windows | Elle dépend du GPU. |
| Le cadrage d'une image large sur la carte haute d'un téléphone | De vrais décors TMDB. |
| Le défilement de l'accueil quand la télécommande y entre | Deux focus de suite, un seul mouvement attendu. |
