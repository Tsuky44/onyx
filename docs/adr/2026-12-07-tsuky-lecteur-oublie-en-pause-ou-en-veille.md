# Un lecteur oublié en pause ou en veille revient à l'accueil

- **Statut :** accepté. Couvert par les tests ; **pas encore essayé sur un vrai Mac refermé ni sur
  une Fire TV télé éteinte**.
- **Date :** 2026-12-07
- **Portée :** `app/lib/screens/player/playback/player_doze_guard.dart` (`PlayerDozeGuard`,
  nouveau), `app/lib/screens/player/playback/sleep_detector.dart` (`SleepDetector`, nouveau),
  `app/lib/navigation/home_return.dart` (`HomeReturn`, nouveau),
  `app/lib/screens/player/hooks/use_playback_handoff.dart` (`leave` attendu),
  `app/lib/screens/player/hooks/playback_reporter.dart` (battement au réveil),
  `app/lib/screens/shell/main_shell.dart` (`_onHomeReturnRequested`),
  `server/handlers/activity.go` (`pausedSince`), `server/handlers/playback_handoff.go`
  (`remotePauseForgottenAfter`, `othersFor`).

## Contexte

Retour de l'utilisateur : sur Mac, il referme parfois l'ordinateur sans quitter la lecture ; sur
Fire TV, il met pause et éteint la télé. En revenant, le lecteur est sur un épisode qu'il a repris
entre-temps ailleurs, et son téléphone lui propose « Reprendre depuis Fire TV » alors qu'il n'y
est plus depuis longtemps.

Deux causes :

1. **Une pause ne s'arrête jamais.** Le lecteur en pause bat toutes les quinze secondes, sans
   limite. La Fire TV dont on éteint la télé garde souvent l'app à l'écran : le serveur la croit
   devant quelqu'un, et la propose aux autres appareils.
2. **Un appareil qui se réveille repart de sa position d'avant.** Un Mac refermé n'est pas une app
   qui quitte l'écran : `PlayerAwayGuard` (TV seulement, sur changement de visibilité) ne le voit
   pas. Au réveil, son battement écrivait sa vieille position, et une écriture en direct l'emporte
   toujours côté serveur (`progress.go`) : elle passait devant l'épisode lu ailleurs.

## Décision

1. **Quinze minutes de pause ferment le lecteur et ramènent à l'accueil** (`PlayerDozeGuard.longPause`).
   Règle de l'utilisateur : « tu n'es pas censé faire quinze minutes de pause, sinon tu relances
   là où tu t'es arrêté ». La sortie est celle de toujours (`PlayerExit` : position envoyée, séance
   fermée), puis `HomeReturn` dépile la fiche d'où partait le lecteur et choisit l'onglet Accueil.
   « Continuer à regarder » reprend ensuite.
2. **Une veille se reconnaît à l'heure du mur** (`SleepDetector`) : les minuteries de Dart suivent
   une horloge qui s'arrête pendant la veille, l'heure du mur non. Un écart de plus de deux minutes
   entre deux relevés est un appareil qui a dormi. Pas d'évènement propre à chaque plateforme : il
   n'en existe pas partout, et l'app ne quitte même pas l'écran. Le seuil est large pour ne pas
   prendre un onglet de navigateur ralenti (une minuterie par minute) pour une veille.
3. **Une veille compte comme une pause** : personne ne regardait. Si la pause, veille comprise,
   atteint quinze minutes, le lecteur revient à l'accueil **sans écrire sa position**, qui date
   d'avant. Plus courte, le lecteur se met en pause et se recale sur le serveur
   (`reconcileWithServer`, comme `PlayerAwayGuard`) : il reste, saute à la position lue ailleurs,
   ou se ferme si le média a été fini ailleurs.
4. **Le rapporteur se garde lui-même** : son battement peut tomber avant le relevé du garde. S'il
   voit la veille, il cède la progression au lieu d'écrire, jusqu'à la prochaine lecture.
5. **Le serveur ne propose plus une pause de quinze minutes** aux autres appareils
   (`remotePauseForgottenAfter`), pour les apps d'avant ce changement. Le tableau de bord
   d'administration la montre toujours.
6. « Regarder ensemble » garde ses propres règles : le garde n'y agit pas.

### Écarté

- **Fermer la séance mais garder le lecteur ouvert**, avec une touche lecture qui relit le serveur
  avant de reprendre : première version, remplacée à la demande de l'utilisateur. Revenir à
  l'accueil est plus simple, et la reprise passe par le chemin habituel.
- **Étendre `PlayerAwayGuard` aux ordinateurs** : il réagit à l'app qui quitte l'écran, ce qu'un
  Mac refermé ne fait pas, et sur ordinateur une fenêtre réduite n'est pas une lecture abandonnée.
- **Refuser côté serveur une progression périmée** : demande de changer le contrat de
  `POST /api/progress`. Gardé pour plus tard si un cas passe entre les mailles.

## Conséquences

- Une pause de quinze minutes, y compris avec un menu ouvert ou « Reprendre ici » affiché, ramène
  à l'accueil. Sur téléphone, l'image dans l'image en pause se ferme aussi.
- Un faux réveil (l'heure du système corrigée de plus de deux minutes) met la lecture en pause et
  la recale : gênant, sans rien perdre.
- Pendant « Regarder ensemble », un réveil cède la progression jusqu'à la prochaine reprise.
