# Un administrateur relance un mot de passe oublié

- **Statut :** accepté
- **Date :** 2026-12-26
- **Portée :** `server/handlers/password_reset.go`, `server/push/signed_out.go`, `packages/onyx_push/`,
  `app/lib/screens/auth/new_password_screen.dart`, `app/lib/services/signed_out_accounts.dart`

## Contexte

Qui oubliait son mot de passe dépendait d'un administrateur qui en tapait un à sa place, puis le lui
disait. Onyx n'a ni adresse e-mail ni numéro : le seul lien avec la personne est son téléphone, qui oubliait
tout en se déconnectant. L'abonnement aux notifications partait avec la session, et l'app effaçait ses clés.

## Décision

1. **L'administrateur ouvre, la personne choisit.** Depuis la fiche du compte, il ouvre une autorisation
   de **30 minutes**, à usage unique. Il ne voit jamais le mot de passe. Taper un mot de passe soi-même reste
   possible. Pas de demande depuis l'écran de connexion : « Mot de passe oublié ? » y dit seulement
   à qui s'adresser et reçoit le lien.
2. **Deux chemins, un seul jeton.** Une notification aux téléphones cochés, et un lien `/?reset=<jeton>` (ou
   le code) pour un téléphone changé ou sans notifications. En ouvrir une nouvelle annule la précédente ; tout
   changement de mot de passe aussi. La base ne garde qu'une empreinte.
3. **Un téléphone déconnecté reste joignable 90 jours, pour ce seul message.** Le serveur garde son adresse
   dans `push_signed_out`, l'app garde ses clés et l'adresse du serveur, sans jeton. Le module natif refuse
   toute autre sorte, même d'un serveur qui n'a pas su la déconnexion.
4. **Seulement s'il s'est déconnecté lui-même**, ou si sa session s'est éteinte d'inactivité. Un appareil révoqué
   est peut-être volé, et le message donne accès au compte.
5. **L'administrateur voit la liste avant d'envoyer** et peut décocher une tablette partagée.
6. **Le changement n'ouvre pas de session.** L'app se connecte ensuite comme d'habitude : la validation en deux
   étapes (ADR-0041) n'est pas contournée. Les autres sessions se ferment, et leurs téléphones apprennent
   que le mot de passe a changé.
7. **Le jeton voyage dans `route`** (`password_reset:<jeton>`), que les deux modules natifs rendent déjà telle
   quelle à l'app. Le message est chiffré de bout en bout : ni Google, ni Apple, ni le relais ne le lisent.

## Conséquences

- Un téléphone déconnecté avant cette version, ou une app qui n'annonce pas `password_reset`, n'est pas
  proposé : il reste le lien.
- Le serveur dit combien de téléphones il vise, pas combien ont reçu : Google et Apple ne le disent pas. Le
  dialogue montre donc toujours le lien.
- Le lien porte l'adresse par laquelle l'administrateur joint le serveur. Si elle est locale, le code vaut
  avec celle de la personne.
- Qui tient un téléphone déconnecté et déverrouillé pendant ces 30 minutes peut reprendre le compte. C'est le
  prix d'un message lisible sans session ; les points 1, 4 et 5 le bornent.
