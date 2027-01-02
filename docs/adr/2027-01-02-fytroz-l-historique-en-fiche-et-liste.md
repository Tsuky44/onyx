# L'historique en fiche et liste

- **Statut :** accepté
- **Date :** 2027-01-02
- **Portée :** `app/lib/screens/settings/pages/activity_page.dart`, `app/lib/screens/settings/widgets/admin/history_*.dart`, `app/lib/screens/settings/widgets/settings_page.dart`, `app/lib/models/playback_history.dart`, `server/handlers/playback_history.go`, `server/handlers/playback_logs.go`, migration 63

## Contexte

Sur un écran de bureau, l'Historique était un tableau d'une ligne par lecture, avec le journal à côté. La page défilait d'un bloc : cinquante lectures plus bas, ni les filtres, ni le jour, ni le journal n'étaient encore à l'écran. Rien ne menait au titre, et trente-huit épisodes de la même série prenaient trente-huit lignes.

Côté serveur, seuls les cinquante derniers journaux sont gardés : impossible de retrouver, ou même de compter, les lectures qui s'étaient mal passées. Et une lecture en échec de moins de trente secondes, gardée exprès pour son journal, n'était rendue par aucune route.

## Décision

**La page.** À partir de 960 × 480, les filtres en haut, la fiche de la lecture choisie à gauche, la liste à droite. Seuls les deux volets défilent, chacun pour soi, et finissent au même niveau. `SettingsPage.body` donne à une page `fill` cette hauteur bornée ; les autres pages d'administration gardent leurs `children`, qui défilent d'un bloc (ADR 2026-12-02-tsuky-administration-pleine-largeur).

**La fiche** montre l'image, le bouton vers la série ou le film, le déroulé, ce que le titre pèse sur le serveur, les mesures et le journal. Le titre s'ouvre par-dessus la page, qui reste montée : au retour, filtres, lecture choisie et défilement n'ont pas bougé.

**La liste** garde l'en-tête du jour collé en haut, et replie les suites d'au moins trois épisodes d'une même série, par personne et par appareil. « À problème » les défait. Le total d'un jour n'apparaît qu'une fois toutes ses lectures chargées.

**Le serveur** range sur la ligne d'historique ce que le journal disait de la lecture (`has_error`, `buffering_events`, nul quand rien n'a été mesuré) : l'état survit au journal. La migration reprend ceux qui existent encore. Il filtre la liste (`since`, `device`, `method`, `q`, `issues`), rend les lectures en échec courtes à l'administrateur seul, et compte les lectures d'un titre.

La capacité `history_details` annonce le tout. Devant un serveur d'avant, l'app ne montre que le filtre par compte et la fiche sans les chiffres du titre.

## Conséquences

- Téléphone, téléviseur et petite fenêtre gardent la liste d'avant, qui ouvre le journal en grand.
- La page s'ouvre sur les sept derniers jours ; une semaine vide propose tout l'historique.
- Les lectures dont le journal était déjà effacé avant la migration restent « pas mesurées » : « À problème » ne les trouve pas.
- La recherche compare les titres en Go, pour ignorer les accents : elle relit tous les titres distincts de l'historique à chaque demande.
- L'historique ne porte pas le fond d'un film : l'app le lit dans la fiche du titre, gardée en mémoire, et montre l'affiche recadrée à défaut.
