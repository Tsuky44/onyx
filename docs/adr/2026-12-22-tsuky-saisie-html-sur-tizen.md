# Sur Tizen, la saisie de texte se fait dans un champ HTML de la page

- Date : 2026-12-22
- Auteur : tsuky
- Fichiers : `app/web/tizen_keyboard.js`, `app/lib/tv/tizen_text_entry.dart`,
  `app/lib/tv/tv_deferred_keyboard.dart`, `app/lib/services/tizen_host*.dart`

## Contexte

Sur un téléviseur Samsung, OK sur un champ n'ouvrait aucun clavier : impossible
de saisir l'adresse du serveur à la connexion. Flutter Web écrit dans un
`<input>` invisible qu'il crée, place et retire lui-même.

La cause précise n'a pas été établie : l'émulateur TV a refusé d'installer le
paquet (certificat). La décision s'appuie sur la documentation Samsung
(« Keyboard/IME ») : un champ qui prend le focus ouvre le clavier, OK sur ce
champ le rouvre, « Terminé » envoie `65376` et « Annuler » `65385`.

## Décision

Sur Tizen, `TvDeferredKeyboard` ne donne plus le focus au champ Flutter. La page
affiche un vrai champ, visible, par-dessus l'app. À sa fermeture, le texte
revient dans le champ Flutter comme une frappe (formateurs, `onChanged`), et
« Terminé » appelle `onEditingComplete` puis `onSubmitted`.

Tous les champs de l'app passant par `TvDeferredKeyboard`, aucun écran n'est
touché.

## Conséquences

- Constaté sur un vrai téléviseur : le clavier s'ouvrait puis se refermait
  aussitôt. Pendant la saisie, la page de Flutter est donc masquée (elle ne peut
  plus reprendre le focus), le champ ne le prend qu'une fois OK relâché, et un
  clic hors du champ ne le referme plus.
- Pendant la saisie, les touches sont pour le champ seul : `tizen_keyboard.js`
  se charge avant `tizen_remote.js` et Flutter pour les leur retirer.
- Le texte n'arrive qu'à la fermeture : une recherche « au fil de la frappe »
  se lance une fois, à la fin.
- webOS, Android TV et Apple TV ne changent pas.
- Reste à constater sur un vrai téléviseur que le clavier s'affiche.
