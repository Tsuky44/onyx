# Un parent pilote les appareils de son enfant

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-18 (« que le parent puisse lancer des
  médias sur les devices de l'enfant via la télécommande »). Côté serveur, vérifié par ses tests.
  Côté app, les tests sont écrits mais pas encore exécutés, et rien n'a été essayé entre deux
  appareils réels.
- **Date :** 2026-12-18
- **Portée :** `server/handlers/remote_children.go`, `remote_control.go`, `remote_control_lookup.go`
  et `remote_state.go` ; dans l'app, `models/remote_control.dart`, `widgets/global/device_picker.dart`,
  `send_to_device_sheet.dart`, `remote_tv_playback.dart`, `child_title_offer.dart` et
  `services/remote_session.dart`.
- **Prolonge** l'ADR 2026-12-18-fytroz-parent-d-un-profil-enfant.
- **Contredit** la décision 4 de 2026-12-03-tsuky-envoyer-sur-un-appareil (« un compte ne commande que
  ses appareils ») parce qu'un parent a déjà la main sur ce que son enfant peut voir : lancer un
  dessin animé sur sa tablette n'ouvre rien de plus.

## Contexte

Un appareil est une session, donc un compte. La télécommande ne montrait que les appareils du compte :
un parent devait prendre la tablette de l'enfant en main, ou passer la télé sur son propre profil, et
la progression partait alors chez lui.

## Décision

1. **Être parent suffit**, comme pour ajouter un titre. Tous les ordres passent : lancer, pause,
   reprise, arrêt, pistes et réglages. Le parent voit aussi ce que l'appareil lit. Aucun autre compte
   n'y gagne rien, pas même le propriétaire du serveur, et un parent retiré perd l'accès à l'ordre
   suivant.
2. **L'appareil reste à l'enfant.** Le titre se lit sur son profil, avec sa progression. Le serveur
   vérifie que l'enfant peut le voir et répond `403` sinon.
3. **Un titre caché se propose à l'ajout** : « Ce titre est caché à Léa », puis « Ajouter et lancer ».
   La question se pose au lieu d'ajouter sans rien dire, parce que le titre reste visible après la
   lecture et qu'un épisode ouvre toute sa série.
4. **Les appareils d'un enfant se rangent sous son nom** dans le sélecteur commun. Une télé partagée
   peut apparaître deux fois : chez le parent, elle lit sur son profil ; chez l'enfant, sur le sien.
   Le téléphone du parent, qui garde souvent le compte de l'enfant, ne se propose pas à lui-même.
5. **L'app demande ces appareils** (`?children=1`). Une app plus ancienne ne saurait pas dire à qui
   ils sont, et les avis « en lecture sur un autre appareil » restent ceux du compte.
6. **L'appareil d'un enfant ne se retient pas** d'un lancement à l'autre, contrairement à la télé : le
   film du soir ne doit pas partir sur la tablette pilotée l'après-midi.

## Conséquences

- Onyx doit être ouvert sur l'appareil de l'enfant, comme pour tout envoi.
- L'enfant voit « Piloté depuis … » et garde la main sur son lecteur : ce n'est pas un verrou.
- Le téléphone du parent se reconnaît à son nom et à sa plateforme, faute d'identifiant d'appareil
  commun à deux sessions. Deux téléphones du même nom se confondent dans un seul cas : celui de
  l'enfant affiche un autre profil au même moment.

## Alternatives écartées

- **Lancer sur le compte du parent et laisser l'appareil y passer** : la tablette de l'enfant
  finirait sur un profil adulte.
- **Ajouter le titre sans demander** : un parent ouvrirait une série entière en croyant lancer un
  épisode.
