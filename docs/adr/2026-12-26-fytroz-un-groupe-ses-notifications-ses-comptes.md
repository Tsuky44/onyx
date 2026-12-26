# Un groupe, ses notifications, ses comptes

- **Statut :** accepté
- **Date :** 2026-12-26
- **Portée :** `server/notify/{settings,catalog,center,inbox}.go`, `server/handlers/{notices_api,push}.go`,
  migrations 52 et 53, `app/lib/screens/settings/notifications`, `app/lib/screens/settings/pages/{notification_groups,my_notifications}_page.dart`
- **Contredit en partie :** [2026-12-25-fytroz-notifications-par-groupes](2026-12-25-fytroz-notifications-par-groupes.md),
  point 2. Il n'y a plus de niveau, d'exception par appareil ni d'écart personnel. Le reste tient.

## Contexte

La 1.3.15 réglait un groupe par un niveau (Essentiel, Équilibré, Tout), des exceptions par sorte et par
endroit (téléphone, ordinateur, cloche), puis laissait chacun s'en écarter. Trois réglages se
superposaient : on ne pouvait pas dire, en regardant un groupe, ce que ses comptes recevaient. Les groupes
étaient un onglet d'« Utilisateurs », et la page « Notifications » de « Mon espace » montrait autre chose.

## Décision

1. **Une notification est dans le groupe, ou non.** `notification_groups.kinds` porte une réponse par
   sorte. Reçue, elle va partout : téléphone, app ouverte, cloche. Le compte ne change rien aux sortes.
2. **Ce que le compte garde.** Ses appareils, le silence, « pas pendant un film », le regroupement par
   titre : où et quand, jamais quoi.
3. **Deux endroits.** « Notifications » est dans « Administration », pour `manage_users` : les groupes, leurs
   notifications, leurs comptes. « Mes notifications » s'ouvre depuis « Mon compte », la cloche et une
   notification ; il montre ce que le groupe envoie, sans le changer.
4. **Une étape hors du groupe ne se dit pas, mais elle compte.** La ligne de la cloche d'une demande
   avance quand même, sans redevenir non lue ; une telle étape n'en crée jamais.
5. **Une sorte absente garde sa réponse.** `PUT` fusionne : une app plus ancienne que le serveur ne décoche
   pas ce qu'elle ne connaît pas. Une sorte que le groupe n'a jamais vue prend `Entry.Default`.
6. **Un groupe neuf est vide**, et se nomme tout de suite. Dupliquer reprend les notifications, pas les
   comptes : un compte n'est que dans un groupe.
7. **Sur un téléphone, l'aperçu est un essai.** Un bouton flotte en bas de l'écran ; il fait tomber la
   notification choisie en haut, où elle arrive vraiment.
8. **Le nom du serveur est un choix du groupe, éteint au départ.** « — sur player.exemple.fr » suivait
   chaque notification dès que le téléphone connaissait deux serveurs. Le serveur le demande maintenant
   dans le message (`name_server`) ; le téléphone, seul à savoir s'il suit plusieurs serveurs et comment on
   les a nommés, l'ajoute. Le choix vaut dès la notification suivante, sans rouvrir l'app.

## Écarté

- **Garder les niveaux comme raccourcis.** Ils obligeaient à se demander si le groupe suivait encore le
  niveau. « Tout cocher », par famille, suffit.
- **Laisser un compte couper une sorte.** Il coupe un appareil ou la nuit ; pour le reste, il a un autre
  groupe.

## Conséquences

- La migration 53 ajoute `notification_groups.name_server`. Absent d'un `PUT`, il ne change pas. L'app ne
  montre l'interrupteur que si le serveur rend ce champ. Les relevés de secours de l'app, pour un serveur
  sans ces réglages, ne nomment plus le serveur.
- La migration 52 convertit les groupes de la 1.3.15 : une sorte est dans le groupe si elle arrivait sur
  son téléphone ou son ordinateur. Les écarts personnels ne sont pas repris. `level`, `overrides` et
  `can_adjust` restent en base sans être lus.
- L'app lit la capacité `notification_kinds`. Sans elle, elle dit que le serveur est trop ancien plutôt
  que de montrer des cases qu'il n'enregistrerait pas. À une app 1.3.15, le serveur répond
  `can_adjust: false` : elle montre ses réglages fermés. Sa page des groupes n'enregistre plus que le nom,
  les comptes et le groupe par défaut.
- Les interrupteurs d'un téléphone d'avant les groupes ne deviennent plus des exceptions du compte.
