# L'anneau ne se pose plus sur un film qui tourne, et le scan d'une télé insiste

- **Statut :** accepté. Signalé par l'utilisateur sur une Apple TV (Harry Potter, le 2026-12-19) :
  au bout d'un long moment, l'anneau de chargement s'affiche alors que le film continue, et parfois
  la lecture s'arrête. Et : connecter une télé par le QR demande parfois deux essais ou plus.
  Causes lues dans le code, sans le journal de la séance ; partie Dart couverte par des tests, partie
  Swift **non compilée** (écrite sous Windows). **Pas encore vu sur une Apple TV.**
- **Date :** 2026-12-25
- **Portée :** `packages/onyx_player_apple` (`StatusMapping.phase`, `AetherPlayer`,
  `NowPlayingCard`), `screens/player/playback/starved_playback.dart` (nouveau),
  `hooks/player_controller_rescue.dart`, `services/tv_link_delivery.dart` (nouveau),
  `screens/settings/tv_link_scanner_screen.dart`, `screens/auth/tv_login_screen.dart`,
  `screens/auth/phone_sign_in_panel.dart`.
- **Prolonge** l'[ADR du 2026-11-24](2026-11-24-fytroz-lecture-figee-rattrapee-et-anneau-qui-s-efface.md)
  (rattrapage) et l'[ADR-0007](0007-appairage-tv-par-lien-local.md) (lien local).

## Contexte

**L'anneau.** Le fichier d'origine se lit par une seule connexion, tenue tout le film
(`heldSourceConnection`). Quand elle tombe, AetherEngine la rouvre et passe en
`.stalled(reconnecting:)`. Dans `PlaybackPhase.derive`, cet état prime sur `.playing`, même quand
AVPlayer lit encore sa réserve. Onyx le traduisait en « tampon vide » : anneau au milieu de l'image,
et `isPlaying` faux, ce qui rendait aussi l'écran à l'économiseur.

**L'arrêt.** Si la source ne revient pas, la réserve se vide. Un tampon vide n'était surveillé
qu'après une recherche (`PlaybackRescue`) ; `FrozenClock` ne juge qu'un moteur qui se dit en lecture,
et `StreamCutRecovery` attend une fin ou une panne annoncée. Une source muette n'avait personne.

**Le scan.** Trois défauts indépendants :

1. tvOS peut reprendre le port d'écoute d'une app suspendue (économiseur, bouton TV). Au retour,
   l'écran montrait toujours l'ancien QR, qui ne menait plus à rien.
2. Le téléphone n'envoyait la session qu'une fois. Sur iPhone, le premier envoi est refusé tant que
   la demande d'accès au réseau local est affichée.
3. « Réessayer » démarrait la caméra deux fois, l'une par l'écran, l'autre par l'aperçu.

## Décision

1. **`StatusMapping.phase` dit ce que fait l'image.** Pendant une reconnexion, première image
   passée, sans tampon ni saut en cours, c'est l'état du transport qui compte.
2. **`StarvedPlayback`** : vingt secondes en tampon sans que la position ni la réserve n'avancent
   font une source muette, rouverte par le chemin d'une coupure (`_recoverCut`). Fichier d'origine
   seulement : rouvrir une session HLS relancerait FFmpeg sur un serveur qui peine déjà.
3. **Un code neuf au retour de veille**, sur la télé et sur le panneau de connexion des apps.
4. **`TvLinkDelivery`** retente l'envoi pendant quinze secondes. Une réponse, même un refus, arrête
   tout ; un 409 après un envoi resté sans réponse vaut un succès.

### Écarté

- **Masquer l'anneau quand la position avance**, côté Dart : `isPlaying` resterait faux, et avec lui
  l'écran allumé et la progression.
- **Renoncer à la connexion unique** : elle règle un débit insuffisant sur les remux 4K.

## Conséquences

- Une reconnexion couverte par la réserve ne se voit plus. Elle reste au journal
  (`source network axis flowing -> reconnecting`), qui dira aussi pourquoi la connexion tombe : cela
  **n'est pas établi**.
- Un téléphone vraiment sur un autre réseau l'apprend au bout de quinze secondes au lieu de cinq.

## À vérifier sur l'Apple TV

1. Couper le réseau quelques secondes en plein film : pas d'anneau tant que la réserve tient.
2. Le couper une minute : l'anneau, puis une reprise seule, à la même seconde.
3. Laisser l'écran de connexion passer en veille, revenir, scanner : connecté du premier coup.
