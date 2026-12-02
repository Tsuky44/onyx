# L'image d'arrivée sort de la pastille

- **Statut :** accepté, points 3 et 4 remplacés le 2026-12-02
  (`2026-12-02-fytroz-la-pastille-montre-la-suite.md`) : l'image se charge dès que le passage est
  connu, la fenêtre ne montre qu'elle, et elle grandit au saut. Demande de l'utilisateur du 2026-12-01 : pendant le compte à rebours, charger
  le moment où la lecture reprend, puis faire aller l'image de la pastille sur l'écran, sans
  chargement visible. Écrit sans Flutter ni FFmpeg sur la machine : le Go est testé (arguments,
  forme, route), **le Dart n'est ni compilé, ni joué, ni vu sur un appareil**.
- **Date :** 2026-12-01
- **Portée :** `server/streaming/previews_arrival.go` (nouveau), `previews.go` ;
  `app/lib/screens/player/playback/skip_arrival.dart` (nouveau), `timeline_previews.dart`,
  `widgets/skip_arrival_flight.dart` (nouveau), `hooks/use_intro_skip_fade.dart`,
  `widgets/onyx/onyx_skip_intro_button.dart`, `onyx_skip_intro_strip.dart`, `player_screen*.dart`,
  `services/api/playback.dart`.

## Contexte

L'image d'arrivée qui s'ouvrait de la pastille au plein écran a été retirée le jour même
(`2026-12-01-fytroz-l-intro-s-eteint-avant-le-saut.md`, « Correction ») : c'était une image de la
barre de lecture, donc une image clé à plusieurs secondes de la cible, en 480 pixels, étirée sans le
cadrage du film, sous un voile qui se levait trop tôt. Le saut s'éteint depuis au noir. L'utilisateur
veut retrouver l'envol, mais juste : l'image qui sort de la pastille est celle où la lecture reprend,
et rien ne se charge à l'écran.

## Décision

1. **Le serveur tire l'image exacte de la seconde d'arrivée.** `GET
   /api/v1/media/:id/previews/at-<seconde>.jpg`, même route et même ticket que les images de la
   barre. FFmpeg décode jusqu'à la seconde demandée (ni `-noaccurate_seek` ni `-skip_frame`), à
   1920 pixels au plus et jamais plus que le fichier, en JPEG de qualité 2. Rien n'est gardé sur le
   disque.
2. **Ses couleurs sont celles du film.** Un JPEG est relu en BT.601 pleine plage : l'image y est
   ramenée depuis la matrice du fichier (celle de la sonde, sinon BT.709 en haute définition et
   BT.601 en dessous, comme le font les lecteurs). Sans cela elle changerait de teinte en rendant
   l'écran à la vidéo. Un fichier HDR passe par le même tone mapping que les images de la barre.
3. **Elle se charge pendant le compte à rebours.** Dès qu'il court, l'écran la demande
   (`SkipArrival.prepare`) ; elle est décodée d'avance et gardée prête. La dernière case de la
   pellicule la montre à la place de l'image de la barre : ce qu'on voit dans la pastille est ce qui
   en sortira.
4. **Elle couvre la vidéo à la place du noir.** `IntroSkipFade` choisit : image prête et pellicule à
   l'écran (`hasArrival`), elle s'ouvre de sa case à tout l'écran en 380 ms (`AppMotion.reveal`), et
   a fini à l'heure du saut ; sinon le noir, comme avant. Avec elle l'image de l'intro garde sa
   lumière jusqu'au bout, et seul le son s'éteint sur les deux dernières secondes.
5. **Le saut ne part que l'écran couvert**, pastille pressée comprise : la recherche, son anneau et
   la vidéo figée restent dessous. L'image tient jusqu'à ce que la lecture défile à l'arrivée (la
   règle d'atterrissage du fondu, inchangée), puis s'efface en 260 ms sur le film qui joue.
6. **Elle se pose à la place exacte de l'image du film** : le cadrage que le moteur applique vraiment
   (`engineVideoFit`, `NativeVideoFraming.frameRect`, zone utile si le moteur la cadre). Ouverte, elle
   rend l'écran sans son fond noir : les bandes qu'il couvrait sont celles de la vidéo.
7. **Elle vit dans la pile du lecteur**, au-dessus du chrome et de l'anneau d'attente, sous les
   questions. Pas sur l'`Overlay` : elle y survivait au lecteur.
8. **En mode léger elle apparaît en fondu à sa place**, sans trajet. Sous « réduire les animations »,
   le saut coupe, comme avant.
9. **Tout ce qui rendait l'image et le son la retire aussi** : interruption en fondu court, sortie et
   arrière-plan d'un coup, garde de 6 s.

### Écarté

- **Un second lecteur préchargé sur la cible**, échangé au moment du saut. Quatre moteurs, une
  instance mpv mise en commun, un second décodeur matériel sur un téléviseur : hors de proportion.
- **Agrandir l'image de la barre.** C'est ce qui a été retiré : ni l'instant, ni la netteté.
- **Garder l'image sur le disque du serveur.** Une image par saut, demandée une fois.
- **La poser sous le chrome**, à la place du voile. Elle sortait alors de derrière la pastille, et
  l'anneau d'attente tournait par-dessus pendant la recherche.
- **L'ouvrir aussi depuis la pastille sans pellicule** (réglage éteint, compte à rebours gelé) : aucune
  image n'y est à l'écran pour en sortir. Le noir y reste.

## Conséquences

- Une extraction FFmpeg de plus par intro quand le saut automatique est allumé : quatre fils, le
  temps de décoder d'une image clé à la cible (quelques dixièmes de seconde, quelques secondes sur un
  4K à GOP long). Arrivée après la fin du compte à rebours, elle ne sert pas : le saut s'éteint au noir.
- Un serveur d'avant cette route répond par une erreur ; trois échecs et l'app ne demande plus.
- **L'image est celle de la cible, pas forcément celle où le moteur se pose.** En lecture directe les
  moteurs cherchent à l'image près. Une session HLS reconstruite ou recopiée peut reprendre à l'image
  clé d'avant : l'image tenue sera alors un peu en avance sur le film qui revient.
- **Sur un film HDR l'image est en SDR**, tone mappée par le serveur. Un écran qui affiche le film en
  HDR, ou un moteur qui le tone mappe autrement, montrera un écart de lumière pendant les 260 ms du
  fondu de retour. Si cela se voit, le serveur n'a qu'à refuser l'image pour ces fichiers : le noir
  revient.
- Une session HLS qui met 3 à 6 s à se reconstruire tient l'image fixe, sans anneau, tout ce temps.
- À vérifier sur l'appareil : l'image tenue et la première image de la vidéo se superposent (cadrage,
  teinte), le trajet depuis la pastille à l'échelle d'un téléviseur, le temps d'extraction sur un 4K.
