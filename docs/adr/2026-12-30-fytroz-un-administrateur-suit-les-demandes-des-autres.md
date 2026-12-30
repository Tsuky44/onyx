# Un administrateur suit les demandes des autres comme les siennes

- **Statut :** accepté
- **Date :** 2026-12-30
- **Portée :** `server/handlers/request_followers.go`, `request_track.go`, `push_requests.go`, `server/notify/catalog.go`

## Contexte

Un administrateur apprenait qu'une demande était faite, puis plus rien : ni la recherche, ni le téléchargement,
ni l'arrivée. Le détail des étapes n'allait qu'à la personne qui avait demandé.

## Décision

1. **Le même suivi, pas un second.** Le relevé lit les demandes de tous (`ScopeAll`) pour un compte qui les
   suit, et les fait passer par le code des siennes : cloche, notifications, carte en direct de l'iPhone.
2. **Un interrupteur dans la famille « Administration »** : `requests_followed`, « Suivi des demandes des
   autres », allumé par défaut et réservé à qui gère les réglages du serveur. Il ne s'annonce jamais
   lui-même. Les étapes annoncées restent celles que le groupe reçoit pour ses propres demandes : un second jeu
   de douze interrupteurs dirait deux fois la même chose.
3. **On sait de qui il s'agit.** La notification porte « Demandée par », et ne dit pas « votre demande ».
4. **Rien en double.** « Nouvelle demande » annonce déjà la demande : l'envoi et l'acceptation font avancer le
   fil sans rien dire. Un titre demandé par deux comptes n'a qu'un fil, celui de l'administrateur s'il est des
   deux.
5. **Pas d'arriéré.** Au premier relevé, seules comptent les demandes de moins de dix minutes et celles qui se
   téléchargent ou se rangent.

## Conséquences

- Avec un tel compte, le serveur lit le compagnon une fois par minute même quand rien n'est en route.
- Éteindre l'interrupteur, ou perdre le droit, retire de la cloche les demandes des autres encore en route.
- Un compagnon qui ne montre pas tout (OnyxHub, ou un compte sans ce droit chez lui) laisse au moins les siennes.
