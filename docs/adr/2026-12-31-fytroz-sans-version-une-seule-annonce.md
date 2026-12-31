# Sans version, une demande ne le dit qu'une fois

- **Statut :** accepté
- **Date :** 2026-12-31
- **Portée :** `server/handlers/{request_track,push_requests}.go`, `server/notify/{notice,requests,inbox}.go`

## Contexte

Un film encore au cinéma n'a pas de version, et le compagnon en cherche une chaque jour. Le temps de la
recherche, il rend la demande « acceptée », puis de nouveau en attente. Chaque aller-retour passait pour deux
étapes : « acceptée » et « aucune version trouvée » arrivaient tous les jours, pendant des semaines.

## Décision

1. **Une recherche qui recommence n'est pas une étape.** D'une attente à « acceptée », rien ne bouge.
2. **Une seule annonce par demande**, « pas encore sorti » et « aucune version trouvée » confondus : la première
   que le groupe reçoit. Le fil le retient (`wait_told`), même si une version est trouvée puis perdue.
3. **La cloche garde la raison du moment**, sans sonner ni redevenir non lue.
4. **Une demande sans version reste suivie 180 jours.** Elle quitte la cloche après 14, comme le reste, mais son
   fil demeure : la version, quand elle arrive, s'annonce.

## Conséquences

- L'heure de la prochaine recherche est dans « Mes demandes », pas dans une notification quotidienne.
- Refaire une demande close ouvre un nouveau fil, qui a droit à son annonce.
