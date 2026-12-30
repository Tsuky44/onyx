# Une seule carte en direct pour toutes les demandes

- **Statut :** accepté, pas encore essayé sur un iPhone
- **Date :** 2026-12-30
- **Portée :** `server/push/live*.go`, `server/handlers/live_downloads.go`, `server/notify/center.go`,
  `relay/src/apns.ts`, `packages/onyx_push/ios`, `app/ios/OnyxLive`, `app/ios/NotificationService`

## Contexte

Sur l'iPhone, l'activité en direct (écran verrouillé, Dynamic Island) n'affichait que « Onyx », un rond bleu
et une barre. Le titre et l'affiche passaient par le trousseau, et iOS le refuse à l'extension pendant
qu'elle dessine une activité (erreur -25291, confirmé par Apple :
<https://developer.apple.com/forums/thread/857673>).

Deux autres défauts, vus le même jour. La fin arrivait deux fois : sur la carte, et en notification. Et une
activité par demande ne sert à rien : iOS n'en montre qu'une par app dans la Dynamic Island.

Enfin, l'appui long montrait la vue d'iOS (l'affiche entière) à la place de notre carte. La cause n'est pas
prouvée.

## Décision

**Contredit l'ADR 2026-12-29-tsuky-lancer-le-direct-iphone-sans-ouvrir-l-app** sur deux points : l'extension
ne déchiffre plus avec le trousseau, et la carte n'est plus une par demande. **Et l'ADR
2026-12-24-tsuky-notifications-web-push-et-relais-iphone**, qui se passait d'un groupe d'apps.

1. **Une carte par compte.** Le fil `downloads` remplace celui de la demande. `push_live_items` garde l'étape
   de chacune ; la carte en montre quatre au plus, ce qui avance d'abord.
2. **Un dossier partagé** (`LiveShelf`, groupe `group.com.tsuky.onyx`) remplace le trousseau : les affiches,
   les mots, et la clé des titres.
3. **Chaque ligne porte son titre chiffré** (`sealTitle`, AES-GCM). Sa clé est tirée de celle de l'abonnement,
   mais à part : les clés des notifications restent au trousseau. Le relais ne voit que des nombres et des
   noms de code.
4. **La carte remplace la notification.** Le serveur l'envoie d'abord, et ne notifie pas le téléphone qui l'a
   reçue. La fin sonne sur la carte si la notification aurait sonné : groupe, silence, film en cours. Une carte
   balayée ou injoignable rend les notifications. Encore faut-il qu'un téléphone n'ait qu'une inscription par
   compte : reconnecté, il gardait celle de son ancienne session, sans carte, qui sonnait en plus. Sa clé le
   reconnaît, car le relais lui rend une autre adresse à chaque demande.
5. **« Disponible » se lit, puis s'en va.** La dernière demande finie, la carte reste ouverte 25 secondes, car
   finir une activité la retire aussitôt de la Dynamic Island. Elle reste ensuite un quart d'heure sur l'écran
   verrouillé, ou jusqu'à l'ouverture de l'app.
6. **L'appui long a trois filets.** Le relais nomme la catégorie, l'app et l'extension la redéclarent à chaque
   fois, et la première image jointe est la bannière avec le parcours : si iOS montre quand même sa vue, elle
   ressemble à la nôtre.
7. **L'image paysage se fond dans le noir.** Apple interdit de changer le fond noir de la Dynamic Island et en
   masque 13 points tout autour : l'affiche en plein fond y était à l'étroit (essayée le 2026-12-30). L'image
   paysage du film monte donc à hauteur de la caméra, à droite, et se dégrade vers le titre, la barre et les
   bords. Un titre sans image paysage prend le haut de son affiche. L'écran verrouillé a la même composition.
8. **La carte montre la demande, pas le téléchargement.** Cinq segments, un par étape ; celui de l'étape en
   cours se remplit. Pendant le rangement, le dossier remplace le grand pourcentage, et le cinquième segment
   suit la copie, que le compagnon chiffre déjà.
9. **« Prêt vers » dit quand tout sera là**, rangement compris (`request_outlook.go`). Le rangement à venir se
   compte à la vitesse du dernier vu. Sans heure du compagnon, elle se déduit de la vitesse, puis de l'allure
   depuis le début ; tant que rien n'a bougé, la carte dit qu'elle la calcule. La barre, elle, vise la fin de
   l'étape : cette heure-là voyage avec le titre chiffré, car le relais écarte les champs qu'il ne connaît pas.

## Écarté

- **Donner à l'extension la clé des notifications.** Plus simple, mais un fichier lu par trois processus
  ouvrirait alors tout ce que le serveur envoie.
- **Garder la notification finale, sans bruit.** Elle s'empile sous la carte : c'est le doublon reproché.
- **« Onyx » et le pourcentage à côté de la caméra.** Le premier essai : une carte posée sur du noir.
- **L'affiche dans le message.** Apple limite une mise à jour à 4 Ko.

## Conséquences

- Le relais se redéploie avant la nouvelle app. Sans cela, la carte n'a qu'un titre et sa fin ne sonne pas.
- Le groupe d'apps doit exister sur le compte Apple. S'il est refusé, la CI renvoie le build sans lui, avec un
  avertissement : la carte n'a alors ni titre ni affiche.
- Une app d'avant garde ses activités par demande (`live_downloads` absent de `PUT /api/me/push`), et la
  nouvelle n'en lance pas sur un serveur sans la capacité `live_downloads`.
- iOS coupe à 160 points de haut : trois lignes sur l'écran verrouillé, deux dans la Dynamic Island.
- Le nouveau dessin et l'heure de fin d'étape demandent une nouvelle app iPhone, pas un nouveau relais.
