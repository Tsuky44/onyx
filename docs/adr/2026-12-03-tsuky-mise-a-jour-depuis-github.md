# La mise à jour de l'app se télécharge depuis GitHub, le serveur sert de secours

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-03 (« fais en sorte que par défaut le
  téléchargement se fasse par GitHub »). Les tests Go de `handlers` et `releasedl` et les tests
  Flutter concernés passent, et `flutter analyze` ne signale rien sur les fichiers touchés. **Rien
  n'a tourné contre le vrai GitHub ni sur un appareil.**
- **Date :** 2026-12-03
- **Portée :** `server/handlers/downloads.go` et `downloads_release.go` (champ `direct_url`),
  `server/releasedl` (préchargement, téléchargement détaché de la requête),
  `app/lib/models/app_download.dart`, `app/lib/services/api/media.dart`,
  `app/lib/widgets/global/app_update_dialog.dart`.
- **Prolonge** l'[ADR-0062](0062-installeurs-pris-dans-la-release-de-la-version.md).

## Contexte

Depuis l'ADR-0062, le serveur tirait l'installeur de GitHub à la première demande avant d'en
envoyer un seul octet. Après chaque nouvelle version, la première app à se mettre à jour attendait
donc tout le transfert sans barre de progression. Le téléchargement depuis GitHub était aussi lié à
la requête : si l'app ou un reverse proxy coupait une réponse restée muette, tout était jeté, et
l'essai suivant repartait de zéro. D'où le « Réessayer » à répétition.

Passer par le serveur n'apporte rien à une mise à jour. Le marquage de l'APK (ADR-0042) ne sert
qu'à une première installation, puisqu'une app installée connaît déjà son serveur. L'intégrité est
vérifiée par la mise à jour elle-même : signature Onyx sur macOS et Windows, signature de l'APK par
Android. Et le CDN de GitHub est en général plus rapide que le débit montant d'un serveur à la maison.

## Décision

1. **`/api/downloads` donne l'adresse GitHub** (`direct_url`) de chaque fichier venu de la
   Release. Un fichier posé dans `DOWNLOADS_DIR` n'en a pas.
2. **L'app se met à jour depuis cette adresse**, et ne la suit que si c'est un fichier de Release
   en HTTPS sur `github.com` (`AppDownload.safeDirectUrl`) : un serveur ne peut pas envoyer l'outil
   de mise à jour ailleurs. Si GitHub échoue, elle repasse par le serveur comme avant. Le dialogue
   refait jusqu'à trois essais avant d'afficher l'échec.
3. **Le navigateur passe toujours par le serveur** : une première installation garde le marquage
   de l'ADR-0042.
4. **Le serveur reste un secours solide** : il télécharge à l'avance le ZIP Windows, le DMG et l'APK
   (`releasedl.Config.Prefetch`). Un téléchargement appartient à la `Source`, plus à la requête :
   l'abandon d'un client ne l'annule plus, et l'essai suivant le rejoint.

## Conséquences

- La mise à jour démarre tout de suite et avance au débit de GitHub, même juste après une nouvelle
  version.
- Les apps ont besoin d'Internet pour aller vite. Sans accès à GitHub, elles se mettent à jour par
  le serveur.
- GitHub voit l'adresse IP des apps qui se mettent à jour.
- Le cache du serveur garde environ 300 Mo par version, même si personne n'y passe.
- Une app d'une version antérieure ignore `direct_url` et continue de passer par le serveur : elle
  profite du préchargement.

## Alternatives écartées

- **Redirection 302 du serveur vers GitHub** : elle casserait le marquage de l'APK dans le
  navigateur (déjà écartée par l'ADR-0062). Elle laisserait aussi l'app sans repli quand GitHub
  ne répond pas.
- **L'app lit elle-même l'API GitHub** : 60 requêtes par heure et par adresse sans
  authentification, et l'app devrait refaire le choix de la Release (celle de la version du
  serveur) que le serveur fait déjà.
