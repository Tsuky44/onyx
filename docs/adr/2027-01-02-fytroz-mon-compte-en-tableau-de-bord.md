# « Mon compte » : un tableau de bord, et des appareils qu'on choisit sur une frise

- **Statut :** accepté
- **Date :** 2027-01-02
- **Portée :** `screens/settings/account/`, `screens/settings/pages/account_page.dart`, `screens/settings/widgets/settings_fill_grid.dart`, `screens/settings/widgets/other_devices_group.dart`, `screens/settings/widgets/otp_security_group.dart`, `screens/settings/widgets/tonight_settings.dart`, `screens/settings/settings_search.dart`, `theme/app_colors.dart`.
- **Complète l'ADR [2026-12-02-tsuky-mon-compte-et-son-profil](2026-12-02-tsuky-mon-compte-et-son-profil.md)** : une seule page, sans onglets, reste la règle.
- **Contredit le point 6 de l'ADR [2026-12-09-tsuky-parametres-utilisateur-pleine-largeur](2026-12-09-tsuky-parametres-utilisateur-pleine-largeur.md)** : la carte des appareils ne s'arrête plus à quatre, et « Déconnecter les autres » devient « Déconnecter tout ».

## Contexte

1. Les colonnes de la page finissaient à des hauteurs différentes.
2. Un compte ancien a des dizaines de sessions ouvertes. La liste disait lesquelles, une par une, et n'offrait que deux gestes : en fermer une, ou toutes.

## Décision

1. **Une grille qui remplit la page** (`SettingsFillGrid`). Une rangée est au moins aussi haute que le contenu de ses cartes, puis les rangées se partagent le reste. Quand le contenu ne tient plus (petite fenêtre, texte agrandi), la page défile. `fitRows`, de « Mes stats », part de hauteurs minimales connues d'avance : les cartes d'ici ont des lignes de texte dont la hauteur ne se connaît qu'une fois posées.
2. **Une frise place chaque appareil à sa dernière activité** : maintenant, aujourd'hui, 7, 30 et 90 jours. Toucher un appareil ou une tranche le choisit, glisser choisit une période. La frise, la liste et la barre du bas lisent la même sélection (`AccountController`).
3. **L'appareil qu'on tient ne se choisit jamais** et n'est jamais déconnecté par un geste groupé. Un filtre de famille retire de la sélection ce qu'il cache : on ne déconnecte que ce qu'on voit.
4. **« Déconnecter tout » demande toujours confirmation**, et montre d'abord ce qu'il va fermer. Renoncer vide la sélection.
5. **Pas de route groupée sur le serveur.** L'app ferme les sessions par quatre, avec la route existante : un serveur ancien en profite, et un échec ne retient pas les autres. Ce qui reste ouvert est dit et reste choisi.
6. **À la télécommande**, les cartes courtes deviennent un seul menu, les tranches de la frise se visent mais pas ses pastilles, et la liste montre ce qui tient avant « Afficher plus » : le bouton du bas reste à quelques pas.

## Conséquences

- « Ajouter un appareil » devient un bouton de la carte. Il ouvre directement la seule possibilité (les installeurs sur un ordinateur), ou les deux au choix sur un téléphone.
- Les codes de secours et la désactivation de la validation en deux étapes ont leur page ; l'activation reste à un geste.
- Épinglé par `account_board_test.dart` : alignement en bas, débordements à six tailles et au texte agrandi, frise, sélection, échec partiel, et accès à chaque commande à la télécommande.
