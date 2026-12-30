# Le téléchargement suivi en direct sur Android

- **Statut :** accepté, pas encore essayé sur un téléphone
- **Date :** 2026-12-30
- **Portée :** `server/handlers/request_pace.go`, `server/handlers/request_track.go`,
  `server/notify/center.go`, `server/push/sender.go`, `packages/onyx_push/android`

## Contexte

Un téléchargement s'annonçait une minute après son début, sur le téléphone comme dans la cloche de l'app
sur PC. Un petit film était parfois déjà arrivé. Sur Android, la barre sautait ensuite de cinq points,
toutes les vingt secondes au mieux.

La page d'une demande, elle, était juste : MediaHub et sorraa savaient tout à temps. Le retard venait du
relevé d'Onyx :

- une minute entre deux relevés tant qu'aucun téléchargement n'était connu ;
- un relevé de plus pour annoncer « trouvée », que le groupe de base ne reçoit pas ;
- rien ne le réveillait quand MediaHub annonçait la suite d'une demande.

## Décision

**Complète l'ADR 2026-12-29-tsuky-lancer-le-direct-iphone-sans-ouvrir-l-app** : l'iPhone garde sa cadence,
puisqu'il fait glisser sa barre lui-même.

1. **Chaque compte a sa cadence.** Quatre secondes pendant un téléchargement, et cinq minutes durant après
   une demande ou un évènement de MediaHub ; vingt secondes quand la suite peut arriver d'un moment à
   l'autre ; une minute sinon. Un compte qui télécharge ne fait pas relire les autres.
2. **Une demande et un évènement réveillent le relevé.** Il n'attend plus son tour.
3. **« Trouvée » ne retarde plus le pourcentage** quand le groupe ne la reçoit pas.
4. **Deux débits.** La cloche, l'iPhone et une app d'avant avancent par paliers : 5 %, et vingt secondes au
   moins. Entre deux, chaque pourcentage part vers les téléphones qui ont dit savoir le suivre
   (`live_progress`, `PUT /api/me/push`), donc cent messages au plus par téléchargement.
5. **Un pourcentage intermédiaire ne réveille personne.** Urgence normale et durée de vie nulle : Google le
   remet tout de suite à un téléphone éveillé et le jette sinon. Les paliers, eux, passent en veille.
6. **Rien ne revient en arrière.** Un envoyeur par téléphone garde l'ordre des messages, une mise à jour
   silencieuse n'est jamais renvoyée, et un verrou empêche un relevé lu trop tôt d'écrire « en cours »
   après « disponible ».
7. **Balayée, la barre ne revient pas** avant l'étape suivante. Le téléphone retient les téléchargements
   qu'il a déjà montrés : celui dont l'annonce s'est fondue dans le résumé d'une nuit s'affiche quand même.
   Touchée, elle reste, puisqu'elle avance encore.

## Écarté

- **Un service au premier plan qui interroge le serveur.** Android l'arrête, il coûte de la batterie, et il
  faudrait joindre le serveur depuis n'importe quel réseau.
- **Une barre animée par le téléphone entre deux messages.** Elle inventerait une avancée que le
  téléchargement n'a pas.
- **Tout envoyer en urgence haute.** Un téléphone en veille se réveillerait jusqu'à cent fois par film, et
  Google rétrograde une app dont les messages urgents ne montrent rien, ce qui est le cas une fois la barre
  balayée.
- **Envoyer chaque pourcentage aux apps d'avant.** Elles ramèneraient à chacun une notification balayée.

## Conséquences

- La première annonce s'améliore dès que le serveur est à jour. La barre à chaque pourcentage demande aussi
  la nouvelle app Android.
- Une version prise longtemps après la demande, sans évènement de MediaHub, se voit en vingt secondes à une
  minute.
- Pendant un téléchargement, Onyx lit MediaHub toutes les quatre secondes, comme le fait déjà la page de la
  demande.
- Un téléphone redémarré perd la barre jusqu'à l'étape suivante : Android efface ses notifications, et rien
  ne distingue ce cas d'un balayage.
