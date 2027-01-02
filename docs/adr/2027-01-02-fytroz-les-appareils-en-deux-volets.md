# Les appareils du serveur en deux volets

- **Statut :** accepté
- **Date :** 2027-01-02
- **Portée :** `pages/admin_devices_page.dart`, `widgets/admin/devices_master_detail.dart`, `widgets/admin/users_master_detail.dart`, `widgets/admin/admin_account_row.dart`, `widgets/admin/user_detail_cards.dart` (`UserDevicesCard`), `widgets/settings_card.dart` (`SettingsCardColumns.alignBottoms`).

## Contexte

L'ADR 2026-12-02-tsuky-administration-pleine-largeur avait laissé la page Appareils dans sa colonne de 860 px. Avec 123 sessions sur 13 comptes, dont 51 pour un seul, il fallait passer toutes celles du premier compte pour voir celles du deuxième. À côté, l'onglet Comptes laissait sa troisième colonne presque vide, et ses colonnes finissaient à des hauteurs différentes.

## Décision

1. **Appareils reprend la forme de Comptes** sur un écran de bureau : les comptes à gauche, les appareils du compte choisi à droite, deux par ligne, sur toute la largeur. « Tous les comptes » est la première ligne et le choix de départ.
2. **Quatre filtres** : tous, actifs, distants, inactifs (30 jours ou plus). Au-delà de dix lignes, le reste vient avec « Afficher tout ».
3. **Le compte choisi est commun aux deux onglets** (`AdminAccountChoice`, gardé dans le `PageStorage` de la page).
4. **Les deux volets finissent au même niveau** : la dernière carte du plus court s'étire (`alignBottoms`).
5. **La fiche d'un compte ne montre plus tous ses appareils** : dix au plus, aucun quand la carte des droits est longue, et « Tout voir » ouvre l'onglet Appareils sur ce compte.
6. **Le téléphone et le téléviseur gardent** un groupe par compte, à la suite.

## Conséquences

- Complète l'ADR 2026-12-02-tsuky-administration-pleine-largeur, dont le point 6 est modifié : les demandes d'accès et les invitations sont sous la liste des comptes.
- Le chiffre « Comptes » des tuiles devient la précision de « Sessions ouvertes » et laisse sa place aux inactifs.
