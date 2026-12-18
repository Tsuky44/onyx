# Un profil enfant ne voit que les titres de son âge

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-18 (« qu'un enfant puisse y aller sans
  voir des choses qu'il ne devrait pas voir »). Côté serveur, vérifié par ses tests. Côté app, les
  tests sont écrits mais pas encore exécutés, et aucun écran n'a été vu tourner.
- **Date :** 2026-12-18
- **Portée :** `server/parental/`, `server/indexer/title_ages.go`, `server/handlers/child_profile.go`,
  `server/handlers/child_watch_lists.go`, la migration 45, `server/codeguard/child_routes_test.go` et
  les handlers qui listent des titres ; dans l'app, `models/user.dart`, `models/title_age.dart`,
  `models/offline_download.dart`, `services/download_manager_io.dart`,
  `screens/settings/widgets/child_mode_dialog.dart` et `screens/library/title_age_dialog.dart`.
- **Prolonge** l'ADR-0078 (« Qui regarde ? » : un profil est un vrai compte) et l'ADR-0001 (droits).
- **Prolongé par** l'ADR 2026-12-18-fytroz-parent-d-un-profil-enfant : un parent ouvre un titre à son
  enfant, quel que soit l'âge. Puis par 2026-12-18-fytroz-la-page-de-l-enfant : il peut aussi lui en
  cacher, et limiter son temps d'écran.

## Contexte

Un foyer se partage un appareil et un serveur. « Qui regarde ? » sépare déjà la progression et les
listes de chacun, et un profil peut demander un code, mais tous les comptes voient tout le
catalogue. Onyx ne lisait aucune classification d'âge.

## Décision

1. **Un profil enfant est un compte qui porte un âge** (`users.child_max_age`, 0 sinon). Pas de
   nouvelle sorte de profil : la progression, les listes, le code et le changement de personne
   marchent déjà. L'app propose 6, 10, 12 et 16 ans ; le serveur accepte de 1 à 17.
2. **Le serveur filtre, l'app affiche.** Toute la règle est dans le package `parental`. Une fiche
   hors limite répond « introuvable », comme une fiche qui n'existe pas. Le ticket de lecture est
   refusé aussi : connaître l'identifiant d'un film ne suffit pas à le lancer. Une limite qui ne se
   lit pas est une erreur, jamais « pas de limite ».
3. **Un âge inconnu est caché.** Une affiche de trop coûte plus cher qu'une affiche qui manque, et
   un administrateur peut classer le titre à la main.
4. **L'âge vient de TMDB**, gardé par identité TMDB (`title_ages`) et lu en tâche de fond : le plus
   strict de la France, de l'Allemagne, du Royaume-Uni et des États-Unis, sinon le plus strict des
   pays qui classent par un nombre. La France seule ne suffit pas, elle classe « tous publics » des
   films que l'Allemagne réserve aux 16 ans. Un âge inconnu est redemandé tous les 30 jours.
5. **Le choix d'un administrateur l'emporte** (`medias.manual_age`), depuis « Âge conseillé… » dans
   le menu « Plus » d'une fiche.
6. **Un profil enfant n'a aucun droit**, quels que soient ceux du compte. Ils ne sont pas effacés :
   ils reviennent quand le mode est retiré. Le mode est refusé au propriétaire et à un titulaire de
   `manage_users`, pour que le serveur ne reste pas sans personne pour le retirer.
7. **Sortir du profil enfant passe par le code des autres profils.** Il existe déjà ; le dialogue du
   mode enfant rappelle d'en poser un. Un second code propre au mode enfant aurait dit la même chose
   deux fois.
8. **Les téléchargements sont filtrés par l'app**, seule à les connaître. L'âge arrive avec le ticket
   de téléchargement et reste dans le manifeste. La file d'un adulte attend pendant la session d'un
   enfant : le serveur la lui refuserait, et elle finirait en échec. L'écran ne propose plus les
   vidéos de l'appareil, dont personne ne connaît l'âge.
9. **Une route oubliée fait échouer un test.** `child_routes_test.go` demande à chaque route ouverte
   à tout compte de dire comment elle tient la limite.

## Conséquences

- À la mise à jour du serveur, un profil enfant se remplit au rythme de la lecture des
  classifications. Les vidéos de famille et les titres que TMDB ne classe pas restent cachés tant
  que personne ne leur donne un âge.
- Un fichier téléchargé avant cette version n'a pas d'âge : il est caché aux enfants tant qu'il n'est
  pas retéléchargé.
- Sans code, un profil adulte s'ouvre toujours depuis « Qui regarde ? ». Le code est demandé par
  l'app, comme avant (ADR-0078).
- La limite vaut pour un compte sur un serveur. Un enfant qui a un compte sur deux serveurs a besoin
  du mode sur les deux.
- Une app plus ancienne est filtrée elle aussi pour tout ce qui vient du serveur, mais elle montre
  encore tous les téléchargements de l'appareil.
- L'historique d'un compte converti reste le sien : ses statistiques comptent ce qu'il a vu avant.

## Alternatives écartées

- **Un profil sans compte**, attaché à celui du parent : il aurait fallu doubler la progression, les
  listes et les sessions.
- **Choisir à la main les titres ou les bibliothèques autorisés** : rien à deviner, mais chaque
  nouveau film serait à classer.
- **Filtrer dans l'app** : une app ancienne ou un simple appel à l'API montreraient tout.
