# Couper les idées pour ce soir

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-28. Vérifié par les tests du serveur ; ceux
  de l'app sont écrits mais n'ont pas tourné sur le poste où ils l'ont été (Flutter absent).
- **Date :** 2026-12-28
- **Portée :** `server/handlers/tonight_choice.go`, `server/handlers/tonight.go`, `server/config/settings.go`,
  migration 56 ; dans l'app, `models/tonight_answer.dart`, `providers/tonight_provider.dart`,
  `screens/settings/widgets/tonight_settings.dart`, `screens/settings/user_admin_actions.dart`.
- **Prolonge** l'ADR 2026-12-25-fytroz-une-idee-pour-ce-soir.

## Contexte

Les idées pour ce soir s'affichaient pour tout le monde, sans moyen de les retirer. L'utilisateur veut
pouvoir les couper pour tout le serveur, et compte par compte, depuis le compte lui-même comme depuis
l'administration, en voyant la même chose des deux côtés.

## Décision

1. **Un réglage pour le serveur** (`tonight_enabled` dans `/api/settings`, vrai au départ), dans
   Administration > Serveur. Il passe avant les choix des comptes sans les effacer.
2. **Un seul interrupteur par compte**, que la personne et l'administration voient tous les deux.
   `users.tonight_off` garde qui l'a coupé : `self`, `admin`, ou vide.
3. **Qui l'a coupé décide qui le remet.** La personne remet ce qu'elle a coupé. Ce qu'un administrateur a
   coupé, elle ne peut pas le remettre, et son écran dit pourquoi. Un administrateur remet les deux ; si la
   personne avait choisi de les couper, l'app le lui dit et demande confirmation.
4. **Un administrateur qui coupe les siennes depuis la liste des comptes** fait son propre choix (`self`).
5. **Couper retire tout** : les cartes de l'accueil et la notification du soir.
6. **Le serveur dit qu'il sait le faire** en envoyant `off` dans `/api/tonight` et `tonight_off` dans la fiche
   d'un compte. Sans ces clés, l'app ne montre pas les interrupteurs.

## Options écartées

- **Deux interrupteurs, un par côté.** Il faudrait expliquer lequel l'emporte, et l'administration ne verrait
  plus la même chose que la personne.
- **Laisser la personne remettre ce qu'un administrateur a coupé.** Couper pour quelqu'un n'aurait servi à rien.
- **La confirmation côté serveur.** Rien n'est perdu en réactivant : c'est une politesse, pas une règle.

## Conséquences

- Une app d'avant reçoit une liste vide et ne montre rien : le réglage vaut aussi pour elle.
- Un groupe de notifications peut encore porter « Une idée pour ce soir » : elle ne part pas pour un compte qui
  l'a coupée.
