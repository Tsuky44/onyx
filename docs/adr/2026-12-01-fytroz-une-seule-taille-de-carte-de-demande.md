# Une seule taille de carte de demande, les saisons en plages

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-01 (« pour One Piece fait un truc pour
  réduire, là c'est abusé, c'est trop grand, faut rendre ça de la même taille que les autres »).
  Écrit sans SDK Flutter : **ni `flutter analyze` ni `flutter test` n'ont tourné**, rien n'a été vu
  sur un appareil. La hauteur visée (144 px) a été mesurée sur la capture de l'utilisateur.
- **Date :** 2026-12-01
- **Portée :** `app/lib/screens/requests/season_ranges.dart`, `widgets/request_season_pills.dart`,
  `widgets/my_request_status_pill.dart` (nouveaux), `widgets/my_request_card.dart`,
  `request_stage.dart`.
- **Amende** l'[ADR du parcours à quatre étapes](2026-11-30-fytroz-le-suivi-par-release-et-le-parcours-a-quatre-etapes.md) :
  un lot aux saisons inégales a lui aussi son parcours.

## Contexte

La carte d'une série dont les saisons n'en sont pas au même point montrait une pastille par saison
et pas de parcours. One Piece en avait vingt-trois, sur six lignes : 323 px de haut contre 144 pour
ses voisines, l'affiche recadrée pour la remplir, et à droite une barre « 0 % » seule, sans rien
qui dise où en était la demande ni qu'un téléchargement tournait (aucun ne tournait).

## Décision

1. **Une ligne de pastilles, une par état** (`RequestSeasonPills`), le plus avancé d'abord, les
   saisons en plages : « S1 · Partielle », « S2 · En cours », « S3 à S23 · Approuvées ». Quand la
   ligne est pleine, « +N » compte les **saisons** cachées, pas les pastilles. Le compte entier
   reste dans l'infobulle, pour les lecteurs d'écran et dans la fiche.
2. **Le regroupement est pur** (`SeasonRanges`) et sert aussi la puce des saisons identiques :
   « Saisons 1 à 8 », « Saisons 1 à 3, 5 ». Deux saisons d'affilée se nomment (« 1, 2 »), la
   saison 0 ne prolonge pas la première, une saison refusée puis redemandée compte une fois.
3. **La place se lit à la mise en page**, par un rendu à part : sous l'`IntrinsicHeight` de la carte
   un `LayoutBuilder` lève une exception, et la largeur des boutons de décision ne se connaît pas
   d'avance. La hauteur de la ligne ne dépend pas de ce qu'elle montre.
4. **Un lot inégal a le parcours des autres**, dessiné d'après `RequestTimeline.journeyStatus` :
   - une étape du compagnon, ou un avancement chiffré, l'emporte sur le statut du lot ;
   - **partiel sans rien en route** : « Demandé » franchi, la suite attendue, et « Une partie est
     là, le reste attend » dessous ;
   - tout ce qui manque a été refusé : le parcours est franchi, rien n'est plus attendu.
5. **Zéro sans étape ne se chiffre plus** pour une demande approuvée ou partielle : c'est l'absence
   de téléchargement, pas un téléchargement à 0 %. La carte et le bandeau suivent la même règle.

## Écarté

- **Une carte qui se déplie.** Elle garderait deux tailles, et le détail est déjà dans la fiche.
- **Des pastilles qui défilent de côté.** Sans souris à molette ni D-pad, rien ne dit qu'il y en a
  d'autres.
- **« +N » qui compte les pastilles.** « S1 · Partielle », « +2 » se lirait deux saisons de plus.

## Conséquences

- Les pastilles cachées restent dans l'arbre, ni peintes ni touchables ni lues : un test les cherche
  par `hitTestable()`. Elles n'ont ni faisceau ni barre qui court.
- Un lot partiel n'a pas de raison d'attente : le serveur la retire (`GroupLots`). La carte ne peut
  donc pas dire pourquoi le reste attend, seulement qu'il attend.
- Le suivi de MediaHub (`transfer`) a 1,5 s pour répondre : s'il manque à une lecture et que
  l'avancement est encore à zéro, le lot se lit « en attente » jusqu'à la lecture suivante.
- Tests : `season_ranges_test.dart` (plages, trous, saison 0, états mêlés),
  `my_request_card_seasons_test.dart` (hauteur, « +N », 320 px, texte agrandi, parcours).
