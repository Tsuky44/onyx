# Une idée pour ce soir

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-25. Côté serveur, vérifié par ses tests.
  Côté app et module Android, les tests sont écrits mais pas encore exécutés, et rien n'a été essayé
  sur un appareil.
- **Date :** 2026-12-25
- **Portée :** `server/tonight/`, `server/handlers/tonight.go`, `server/push/`, `server/background.go`,
  migration 49 ; dans l'app, `providers/tonight_provider.dart`, `screens/home/home_tonight_card.dart`,
  `services/push/push_notifications.dart` ; `packages/onyx_push` (canal Android).
- **Prolonge** l'ADR 2026-12-24-tsuky-notifications-web-push-et-relais-iphone.

## Contexte

Onyx ne proposait rien de lui-même. L'assistant recommande des titres, mais il faut l'ouvrir, lui
écrire, et que l'administrateur ait réglé un service d'IA. « À découvrir » tire au hasard. Les
maquettes des notifications montraient « Une idée pour ce soir », et l'utilisateur a demandé qu'elle
existe.

## Décision

1. **Un film du serveur, choisi par le serveur, sans IA.** Les genres (`media_genres`) et l'historique
   du compte sont déjà en base. Chaque film non vu reçoit une note : la part de genres qu'il partage
   avec les vingt derniers titres terminés, les plus récents pesant davantage. L'idée est tirée parmi
   les douze mieux notés. Rien ne sort du serveur et rien ne se règle.
2. **La raison est dite, ou tue.** « Parce que vous avez regardé X » n'apparaît que si X et le film
   partagent au moins la moitié de leurs genres.
3. **Une idée par jour et par compte, gardée en base** (`tonight_ideas`). Le téléphone, la télévision
   et la notification disent le même film. La journée commence à 6 h, comme celle du temps d'écran.
   « Autre idée » et « Déjà vu » en donnent une autre. Un film proposé ne revient pas avant trente
   jours, sauf s'il ne reste rien d'autre.
4. **Ni vu, ni commencé, ni hors de l'âge.** Un film vu dans un autre fichier compte comme vu ; un film
   commencé est déjà dans « Reprendre la lecture ». La limite d'un profil enfant s'applique au choix
   et à chaque relecture.
5. **La notification se demande.** Une par jour, à partir de 19 h dans le fuseau du serveur (`TZ`),
   coupée par défaut, réglée par appareil. Elle n'attend un téléphone éteint que quatre heures. Elle
   existe sans compagnon de demandes : `GET /api/me/push` l'annonce toujours.

## Options écartées

- **L'assistant (IA).** Il coûte, il se règle, et enverrait l'historique dehors chaque jour sans que
  personne l'ait demandé.
- **Les recommandations de TMDB.** Elles proposent surtout des titres que le serveur n'a pas.
- **Les séries.** Une soirée se remplit d'un film ; commencer une série est une autre décision, et les
  nouveaux épisodes ont déjà leur notification.
- **Choisir dans l'app.** Deux appareils proposeraient deux films, et la notification un troisième.

## Conséquences

- Un film que TMDB n'a pas identifié n'a pas de genre : il ne sort que faute de mieux.
- Sans historique, l'idée est tirée au hasard, sans raison affichée.
- L'heure est la même pour tout le serveur : un compte dans un autre fuseau la reçoit à l'heure de la
  maison.
- Les boucles de fond quittent `main.go`, qui atteignait 800 lignes, pour `background.go`.
