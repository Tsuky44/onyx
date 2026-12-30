# Le calendrier n'ajoute plus les séries de la bibliothèque

- **Statut :** accepté. Écrit sans Flutter sur le poste : la partie app n'est **ni compilée, ni testée** à
  cette date.
- **Date :** 2026-12-30
- **Portée :** `server/calendar/calendar.go`, `server/handlers/calendar.go`,
  `server/handlers/calendar_sources.go`, `app/lib/providers/calendar_provider.dart`,
  `app/lib/models/calendar.dart`, `app/lib/screens/calendar/widgets/`.
- **Contredit** le point 1 de l'ADR 2026-11-27-tsuky-calendrier-sorties-serveur : la source `server` disparaît.

## Contexte

La source `server` mettait au calendrier de chaque compte jusqu'à 60 séries de la bibliothèque ayant reçu un
épisode depuis 180 jours. Un compte neuf s'ouvrait donc sur des dizaines de « Séries suivies » que personne
n'avait suivies :

- la fiche de ces séries disait « Suivie », et le premier appui sur le bouton les retirait ;
- leurs nouveaux épisodes n'étaient pas notifiés, car `showFollowers` ne compte pas cette source ;
- la date lue était celle de l'ajout du fichier : une série terminée, ajoutée récemment, y entrait aussi.

## Décision

1. **Une série n'entre au calendrier que par le compte** : il la regarde (`watching`), la suit (`followed`) ou
   l'a demandée (`request`). Un compte neuf part d'un calendrier vide.
2. **L'app écarte la source `server`** qu'un serveur plus ancien envoie encore, au calendrier comme dans
   « Séries suivies ». Toute raison qu'elle ne connaît pas est écartée de même.
3. Le filtre « Sur le serveur » de l'agenda du téléphone disparaît avec elle.

Écarté : garder ces sorties au calendrier sans les dire suivies. L'utilisateur a préféré un calendrier vide au
départ.

## Conséquences

- La règle vaut aussi pour les comptes existants : les séries qui n'étaient là que par la bibliothèque
  disparaissent. Les suivis, les retraits et les séries regardées ne changent pas.
- Rien à migrer : cette source se recalculait à chaque lecture, elle n'était pas enregistrée.
- Une série de la bibliothèque qu'on n'a pas commencée se suit depuis sa fiche.
- Une application plus ancienne reçoit moins de séries d'un serveur à jour ; son filtre « Sur le serveur »
  reste vide.
