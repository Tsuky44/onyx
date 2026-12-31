# Un téléphone annonce une demande une seule fois

- **Statut :** accepté
- **Date :** 2026-12-31
- **Portée :** `server/notify/phone.go`, `server/push/subscriptions.go`, `packages/onyx_push`

## Contexte

L'app suit plusieurs comptes d'un même serveur, et chacun a son abonnement, avec ses clés. Depuis qu'un
administrateur suit les demandes des autres, un iPhone avec deux comptes recevait deux cartes en direct et deux
notifications pour le même film. Le serveur ne savait pas que c'était le même téléphone, et iOS n'offre pas à
l'app de taire une notification déjà envoyée.

## Décision

1. **Le téléphone a un nom.** L'app l'envoie avec chaque abonnement (`phone`). Il vient de l'identifiant que le
   système donne à l'app, brouillé avec la clé du serveur : deux serveurs ne peuvent pas le rapprocher, et une
   sauvegarde restaurée sur un autre téléphone n'emporte pas le nom.
2. **Un seul compte parle, pour les demandes et l'administration.** D'abord celui qui y montre déjà ce
   téléchargement, puis celui dont la carte est là, puis celui ouvert dans l'app, puis le plus ancien. Changer de compte
   en cours de route n'allume donc pas une seconde carte.
3. **Rien ne se perd.** Un compte ne se tait que si l'autre reçoit la même sorte et suit la même demande. L'envoi et
   l'acceptation, que seul le demandeur apprend, arrivent toujours. La cloche de chaque compte garde tout.
4. **« Nouvelle demande » ne va pas à qui l'a faite** par un autre de ses comptes sur ce téléphone.
5. **L'iPhone vérifie aussi.** App ouverte, c'est elle qui lance la carte : elle s'abstient quand un autre compte du
   même serveur montre déjà la demande.

## Conséquences

- Une app d'avant n'envoie pas de nom : rien ne change pour elle.
- Les nouveaux épisodes, les listes et la sécurité restent propres à chaque compte.
- Qui a la parole pendant un téléchargement est gardé en mémoire : après un redémarrage du serveur, c'est la
  carte, puis le compte ouvert.
