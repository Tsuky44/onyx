# Seul le groupe décide des notifications d'administration

- **Statut :** accepté
- **Date :** 2026-12-31
- **Portée :** `server/notify/{settings,center}.go`, `server/handlers/{mediahub,request_followers}.go`
- **Contredit en partie :** [2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes](2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes.md),
  point 5, pour la seule famille « Administration ». Le reste tient.

## Contexte

Des comptes qui administrent le serveur, rangés dans un groupe sans aucune notification d'administration,
recevaient les demandes des autres. Le droit `manage_settings` suffisait, à cinq endroits :

- « Suivi des demandes des autres », apprise par une mise à jour, est entrée cochée dans tous les groupes ;
- le flux que l'app relève quand les notifications instantanées manquent ne regardait que le droit ;
- une app d'avant les groupes suivait ses propres interrupteurs ;
- une annonce gardée pour la fin d'un film partait même si le groupe avait changé ;
- une demande d'un autre compte, rendue par le compagnon parmi « les siennes », était annoncée, et l'était à
  nouveau à chaque relevé.

## Décision

1. **Le droit permet, le groupe décide.** Un compte peut tout administrer et ne rien recevoir.
2. **Une nouvelle sorte d'administration n'entre pas dans un groupe qui refuse déjà toutes les autres.** Ailleurs,
   elle garde la réponse du catalogue.
3. **`GET /api/requests/feed` répond 403 hors du groupe.** Toutes les versions de l'app lisent ce code comme
   « pas de flux ici » : rien à mettre à jour sur les téléphones.
4. **L'étape d'une demande d'un autre demande deux oui** : la sorte, et « Suivi des demandes des autres »
   (`Settings.Hears`).
5. **Une demande au nom d'un autre compte d'Onyx n'est jamais « la sienne »**, même si le compagnon le dit. Un
   nom que personne ne porte ici reste celui du compte chez le compagnon.

## Conséquences

- Une app d'avant les groupes garde un seul choix à elle : l'idée du soir, qu'elle a demandée elle-même.
- Un groupe où la nouvelle sorte a déjà été enregistrée cochée le reste : la décocher suffit.
