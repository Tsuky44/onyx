# La page de l'enfant chez son parent

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-18 (cacher un titre, sélection
  seulement, « Ajouté pour toi », et « la page d'administration de l'enfant chez le parent […] des
  limites de temps à l'enfant par jours ou par semaines »). Côté serveur, vérifié par ses tests.
  Côté app, les tests sont écrits mais pas encore exécutés, et rien n'a été essayé sur un appareil.
- **Date :** 2026-12-18
- **Portée :** `server/parental/`, `server/handlers/child_page.go`, `screen_time.go`,
  `child_guardians.go`, `playback_tickets.go` et `remote_control.go`, migration 47 ; dans l'app,
  `screens/settings/pages/child_page.dart`, `screens/settings/widgets/child/`,
  `screens/player/hooks/screen_time_watch.dart`, `screens/library/child_title_items.dart` et
  `screens/home/home_recent_rows.dart`.
- **Prolonge** les ADR 2026-12-18-fytroz-profil-enfant et 2026-12-18-fytroz-parent-d-un-profil-enfant.

## Contexte

Un parent pouvait ajouter un titre à son enfant et piloter ses appareils, chaque geste à un endroit
différent. Il ne pouvait ni cacher un titre de son âge, ni savoir ce que l'enfant regarde, ni dire
quand s'arrêter.

## Décision

1. **Une page par enfant**, dans les paramètres du parent (« Mes enfants »). Être parent suffit,
   comme pour le reste ; un autre compte reçoit un `404`, propriétaire du serveur compris. Le parent
   y règle l'âge du profil, mais ne retire pas le mode enfant : ce serait rendre au compte ses droits
   sur le serveur, ce qui reste à `manage_users`.
2. **Un titre est ajouté ou caché, jamais les deux.** Les deux choix tiennent dans `child_titles`,
   que ses index uniques limitent à une ligne par titre : le dernier geste gagne. Retirer l'un ou
   l'autre rend la main à l'âge. Cacher a sa propre route, parce qu'un serveur plus ancien ignorerait
   un champ de plus dans l'ajout et ouvrirait le titre qu'on voulait cacher. Depuis le 2026-12-19,
   « Ajouter » cherche aussi les titres depuis la page et les coche un à un, dans le panneau des
   listes (`screens/lists/add/title_pick_panel.dart`) et par la même route : aucun changement serveur.
3. **« Sélection seulement »** ignore l'âge : l'enfant ne voit que les titres ajoutés.
4. **Le temps d'écran** se compte par jour, par semaine, et s'arrête au coucher. La première limite
   atteinte arrête la lecture. Trois choix :
   - Le temps vient de `playback_history`, qui exclut déjà les pauses. Un compteur à part finirait
     par contredire l'historique affiché sur la même page.
   - Une journée commence à six heures, à l'heure du serveur. Le coucher dure jusque-là, et un film
     fini à minuit vingt compte pour la soirée. L'horloge de l'appareil est dans les mains de
     l'enfant.
   - « Laisser encore 30 min » pose une heure de fin qui ouvre tout jusque-là. Une rallonge de la
     durée du jour n'ouvrirait rien après le coucher.
5. **Le serveur tient la limite, l'app l'explique.** Le lecteur lit `GET /api/me/screen-time`,
   prévient cinq minutes avant et s'arrête avec un message. Le serveur refuse les tickets de lecture
   et de diffusion (`423`), et retire ceux qui circulent toutes les quinze secondes : une app plus
   ancienne ou un téléviseur s'arrête aussi. `423` plutôt que `403`, que l'app comprend comme « ce
   titre est caché » et propose d'ajouter.
6. **« Ajouté pour toi »** montre à l'enfant, sur son accueil, ce que ses parents ont ajouté depuis
   un mois.

## Conséquences

- Le serveur doit connaître son fuseau (`TZ`). Sinon le coucher se décale de une ou deux heures : la
  page du parent compare l'heure du serveur à celle du téléphone et le dit.
- Une diffusion sur un téléviseur (Chromecast, AirPlay, DLNA) s'arrête avec le temps, mais ne le
  consomme pas : l'app n'envoie pas ces lectures à l'historique.
- Un fichier téléchargé s'arrête tant que l'app joint le serveur. Hors ligne, rien ne l'arrête.
- Un téléchargement se lance à toute heure : il ne se regarde pas.
- Les titres retirés du serveur gardent leur choix en base, sans paraître sur la page.

## Alternatives écartées

- **Un code parental pour rallonger le temps sur l'appareil de l'enfant** : le parent a son
  téléphone, et un code finit par être connu.
- **Compter sur l'appareil** : deux appareils donneraient deux fois le temps, et l'horloge se change.
- **Couper net sans prévenir** : l'enfant croirait à une panne.
