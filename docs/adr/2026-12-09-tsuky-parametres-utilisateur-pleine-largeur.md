# Les paramètres de l'utilisateur prennent toute la largeur, et Téléchargements rejoint Cet appareil

- **Statut :** accepté. Couvert par les tests Dart (`app/test/settings_card_row_test.dart`,
  `app/test/settings_screen_test.dart`, `app/test/servers_center_test.dart`,
  `app/test/account_linking_screen_test.dart`, `app/test/settings_navigation_map_test.dart`).
  Les écrans n'ont pas encore été vus tourner sur un téléviseur.
- **Date :** 2026-12-09
- **Portée :**
  - Maquette retenue : « v2 · Fusion » de la maquette « Onyx · Refonte des paramètres
    (utilisateur) ».
  - App, `screens/settings/` :
    - socle : `widgets/settings_page.dart` (`inlineDescription`, `userColumnMinWidth`) et
      `widgets/settings_card.dart` (`SettingsCardColumns.minColumnWidth`, `fitting`) ;
    - `widgets/settings_scope.dart` (`SettingsHeading`) ;
    - nouveaux `widgets/device_summary_card.dart` et `widgets/download_settings_groups.dart` ;
    - pages : `pages/device_page.dart`, `pages/account_page.dart`, `pages/my_stats_page.dart`,
      `pages/playback_page.dart` et `pages/servers_page.dart` ;
    - `servers/servers_center.dart`, `servers/server_detail.dart` (`compact`) et
      `servers/server_list.dart` (`ServersToFinish`) ;
    - `widgets/settings_tile.dart` (`compactTrailing`) et `widgets/device_tile.dart` ;
    - `settings_categories.dart` et `settings_search.dart` ;
    - `pages/downloads_page.dart` est supprimé.

## Contexte

Les pages de l'utilisateur (Mon compte, Mes stats, Lecture, Cet appareil, Téléchargements,
Serveurs) restaient dans une colonne bornée à 1200 px (ADR 2026-12-01-tsuky-parametres-en-cartes,
§2). Elles gardaient aussi leur description sous le titre, alors que l'administration était déjà
passée en pleine largeur (ADR 2026-12-02-tsuky-administration-pleine-largeur). Sur un écran large,
la moitié de la fenêtre restait vide.

Deux pages étaient presque vides :
- **Téléchargements et stockage** : trois cartes. Elles ne concernent que cet appareil, comme
  « Cet appareil » lui-même (ADR-0100).
- **Serveurs** : une liste et une seule fiche, côte à côte. Avec deux serveurs, il fallait cliquer
  pour voir l'autre.

## Décision

1. **Pleine largeur.** Dans l'écran des paramètres, les pages de l'utilisateur prennent toute la
   largeur, comme l'administration. Leur description tient sur la ligne du titre
   (`inlineDescription`). Ouverte seule, sous sa barre (« Gérer les serveurs »), une page garde sa
   colonne bornée (`maxWidth`).
2. **Colonnes adaptatives.** `SettingsCardColumns` reçoit une largeur minimale de colonne
   (`SettingsPage.userColumnMinWidth`, 340 px) :
   - quand trois colonnes ne tiennent pas, elles se replient en deux avant de s'empiler ;
   - la troisième passe sous la première ;
   - avec des parts inégales (`flex`), c'est la colonne la plus étroite qui décide.

   Sur un téléphone et sur un téléviseur, tout s'empile dans l'ordre de lecture (ADR-0121).
3. **Téléchargements rejoint Cet appareil.** La page devient « Affichage, téléchargements, stockage,
   aide ». Elle s'ouvre sur une carte d'identité de l'appareil, qui montre la place prise hors ligne
   (épisodes et films) et propose « Retirer les vus ». Suivent trois colonnes, sous des intertitres :
   - Affichage ;
   - Téléchargements et stockage ;
   - Aide.

   L'adresse `downloads` reste valable : c'est une ancre de « Cet appareil »
   (`SettingsCategory.anchors`). Les liens et la recherche y mènent toujours.
4. **Serveurs en fiches.** Sur un écran large (hors téléviseur), chaque serveur a sa fiche sur une
   seule colonne (`ServerDetail.compact`), côte à côte avec les autres. « À finir » et « Ajouter un
   serveur » sont dessous. Sur un téléphone et sur un téléviseur, la liste reste et la fiche s'ouvre
   en page, comme avant (ADR 2026-12-08-tsuky-centre-des-serveurs).
5. **Lecture** s'organise en deux colonnes sous les intertitres de portée « Votre compte » et « Cet
   appareil ». Les cartes ne répètent donc plus leur portée.
6. **Mon compte.** « Déconnecter les autres » passe du coin de la carte des appareils au bas de leur
   liste. Dans une colonne étroite, le bouton ne laissait plus de place au titre.
   Ses colonnes sont rangées pour qu'en se repliant, la sécurité et la synchro, courtes, passent
   sous les appareils. Un appareil garde sa pastille et son icône sur sa ligne
   (`SettingsTile.compactTrailing`) : sous 440 px, seuls les contrôles larges passent sous le titre.

Contredit l'ADR 2026-12-01-tsuky-parametres-en-cartes (§2) : les pages de l'utilisateur ne sont
plus bornées à 1200 px.

Contredit l'ADR 2026-12-02-tsuky-administration-pleine-largeur (point 1) : la pleine largeur n'est
plus réservée à l'administration.

Contredit le tableau de l'ADR-0100 : « Téléchargements et stockage » n'est plus une page, mais une
section de « Cet appareil ».

## Conséquences

- La navigation compte une entrée de moins pour un membre.
- Une page qui reçoit plus de trois colonnes doit vérifier qu'elle tient à 340 px par colonne.
  Une carte dont l'en-tête porte un bouton large doit le mettre dans sa liste.
- Les tests qui ouvrent « Cet appareil » fournissent `DownloadManager`, `DownloadPreferences` et
  `NetworkStatus`, comme l'app.
- Avec beaucoup de serveurs, les fiches se replient en lignes de deux ou trois. Au-delà d'une
  dizaine, la liste serait plus lisible : à revoir si quelqu'un en a autant.
