# Un parent ajoute des titres à un profil enfant

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-18 (« sur l'utilisateur on puisse
  rajouter un gestionnaire/parent qui pourra ajouter ensuite des séries à l'enfant »). Côté serveur,
  vérifié par ses tests. Côté app, les tests sont écrits mais pas encore exécutés, et aucun écran n'a
  été vu tourner.
- **Date :** 2026-12-18
- **Portée :** `server/parental/guardian.go`, `server/handlers/child_guardians.go`, la migration 46,
  `added_for` sur le ticket de téléchargement ; dans l'app,
  `screens/settings/widgets/guardians_dialog.dart`, `screens/library/child_title_items.dart`,
  `models/title_children.dart`, `models/user.dart` et `models/offline_download.dart`.
- **Prolonge** l'ADR 2026-12-18-fytroz-profil-enfant. **Prolongé par** l'ADR
  2026-12-18-fytroz-un-parent-pilote-les-appareils-de-son-enfant et par l'ADR
  2026-12-18-fytroz-la-page-de-l-enfant.

## Contexte

Un profil enfant ne voit que les titres de son âge, et un âge inconnu est caché. Le seul moyen de lui
ouvrir un titre était « Âge conseillé… », réservé à `manage_library`, qui change l'âge pour tous les
enfants du serveur. Un parent qui n'administre rien ne pouvait donc rien pour le sien, et un
administrateur devait mentir sur l'âge d'un film pour l'ouvrir à un seul enfant.

## Décision

1. **Un administrateur donne des parents à un profil enfant** (`child_guardians`), autant qu'il veut,
   depuis « Parents… » dans la liste des comptes. Même droit que le mode enfant : `manage_users`. Un
   profil enfant n'est jamais parent.
2. **Être parent n'est pas un droit de plus sur le serveur.** Un compte sans aucun droit ajoute un
   titre à son enfant, et à lui seul. Même le propriétaire doit se choisir comme parent : la liste dit
   ainsi tout ce qui peut ouvrir un titre à l'enfant.
3. **L'ajout est une exception à l'âge, écrite au même endroit que lui** (`parental.Limit`). Le
   catalogue, les listes, le calendrier, les soirées et les tickets de lecture la suivent sans rien
   savoir d'elle. Elle l'emporte sur tout âge, y compris un 18 choisi par un administrateur.
4. **Un ajout suit l'identité TMDB du titre**, comme l'âge : il couvre les deux versions d'un film,
   et une fiche corrigée en un autre titre redevient cachée. Une vidéo que TMDB ne connaît pas se
   retient par sa fiche. Ajouter une série ouvre ses saisons présentes et à venir.
5. **L'ajout se fait depuis la fiche**, dans « Plus » : « Ajouter à Léa », puis « Retirer de Léa ». La
   ligne dit pourquoi le titre est caché, et reste grisée quand l'enfant le voit déjà à son âge.
6. **Les enfants et les parents voyagent avec le compte** (`children`, `guardians`), pour que le menu
   soit complet dès l'ouverture d'une fiche et que l'app sache si le serveur connaît les parents.
7. **Un fichier téléchargé garde les enfants à qui le titre a été ajouté** (`added_for` du ticket),
   à côté de son âge : l'app filtre seule les téléchargements.

## Conséquences

- Retirer un parent ne retire pas ce qu'il a ajouté : l'enfant ne perd pas sa série parce que la
  liste change. Un autre parent peut la lui reprendre.
- Retirer le mode enfant garde les parents et les titres en base, sans effet, et les retrouve si le
  mode revient.
- L'app d'un parent lit ses enfants dans son profil : il les voit au prochain lancement après avoir
  été choisi, ou tout de suite s'il s'est choisi lui-même.
- Un fichier déjà téléchargé garde ce que disait son ticket. Un titre repris à l'enfant reste visible
  hors ligne sur l'appareil où il est téléchargé, tant que le fichier n'est pas effacé.
- Sur un téléviseur, la fiche n'a pas de menu « Plus » : l'ajout se fait depuis un téléphone, un
  ordinateur ou le web.

## Alternatives écartées

- **Un droit « ajouter des titres aux enfants »** : il aurait ouvert tous les enfants du serveur à
  tous ceux qui l'ont. Le lien entre un parent et son enfant dit exactement qui agit sur qui.
- **Laisser le parent changer l'âge du titre** : l'âge vaut pour tout le monde, et un autre enfant
  verrait le film.
- **Retenir la fiche plutôt que l'identité TMDB** : un fichier mal reconnu, autorisé puis corrigé,
  laisserait l'enfant devant un tout autre film.
