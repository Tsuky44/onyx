# Un seul sélecteur d'appareil pour piloter et pour lire ailleurs

- **Statut :** accepté. Couvert par les tests de l'app ; **pas encore regardé tourner sur un
  appareil réel**.
- **Date :** 2026-12-04
- **Portée :** côté app, `widgets/global/device_picker.dart` et `device_picker_row.dart`
  (nouveaux), `remote_tv_picker.dart`, `send_to_device_sheet.dart`, `send_to_device_button.dart`,
  `screens/library/movie_detail_screen.dart`, `show_hero_actions.dart`. Prolonge
  `2026-12-03-tsuky-envoyer-sur-un-appareil.md` et `2026-12-03-tsuky-le-telephone-pilote-la-tele.md`.

## Contexte

Demande de l'utilisateur : refaire le menu de choix des appareils à piloter, et qu'il serve aussi
au choix de l'appareil quand on envoie un média ailleurs. Les deux fenêtres (« Piloter un
appareil » et « Envoyer sur un appareil ») avaient chacune leur relecture de la liste, leurs états
et leur ligne, avec des règles différentes : l'une cachait les appareils où Onyx est fermé,
l'autre les grisait. Maquettes validées le 2026-12-04 (canevas « Onyx — Choix de l'appareil »).

## Décision

1. **Un seul widget, `DevicePicker`**, porte la liste du compte relue toutes les 4 s, les trois
   états (chargement, erreur avec « Réessayer », aucun appareil), le message d'un échec et la
   question avant d'agir. Les deux fenêtres ne lui donnent que leur en-tête, le statut d'une
   ligne, son badge ou son action, et ce que fait un toucher (`onPick`, qui rend le message
   d'échec ou rien).
2. **Trois sections** : « Cet appareil » en tête (« Ce téléphone », « Cette tablette », « Cet
   ordinateur », « Ce navigateur »), « Onyx ouvert · N », puis les appareils où Onyx est fermé,
   **repliés** sous « N appareils hors ligne ». Dépliés, ils ne se touchent pas.
   Contredit la décision 10 de `2026-12-03-tsuky-le-telephone-pilote-la-tele.md` (la liste ne
   montre que les appareils où Onyx est ouvert) parce qu'une télé absente de la liste ne dit pas
   quoi faire, alors que « hors ligne, ouvrez Onyx dessus » le dit ; la raison de la décision
   tient toujours, puisqu'un appareil hors ligne ne se touche pas.
3. **Piloter** : toucher « Ce téléphone » arrête de piloter ; l'appareil piloté porte le badge
   « Piloté », et le bas de la fenêtre propose « Ouvrir la télécommande ».
4. **Lire sur…** : depuis une fiche, la fenêtre rappelle le titre et, si le compte a une
   progression, propose « Reprendre à … » ou « Depuis le début » (`from_start` de l'ordre
   `play`). Depuis le lecteur, elle devient « Continuer sur… » et dit la seconde où la lecture
   reprendra. Un appareil qui lit déjà, ou qu'une autre personne utilise, **demande
   confirmation** dans sa ligne avant d'être remplacé.
5. La ligne montre ce qu'un appareil lit, avec sa progression, dans les deux usages.

### Écarté

- **« Lire ici » depuis une fiche** : quand le téléphone pilote une télé, la lecture « ici » ne
  passe pas par le même chemin que « Lecture » (`PlaybackLauncher.playHere`) ; la ligne « Ce
  téléphone » n'apparaît donc que dans « Piloter » et, sans toucher, dans le lecteur.
- **Lignes fantômes pendant le chargement** (maquette) : le rond habituel reste, en attendant
  que `LoadingView` sache se faire compact.

## Conséquences

- Une évolution du choix d'appareil (réveil d'une app fermée, tri, recherche) se fait à un seul
  endroit.
- Épinglé par `app/test/remote_control_test.dart` (appareils repliés, confirmation avant de
  remplacer, « Depuis le début ») et `app/test/remote_session_test.dart` (rangement des
  appareils, « Ce téléphone » arrête de piloter).
