# L'administration sur toute la largeur, en cartes serrées

- **Statut :** accepté
- **Date :** 2026-12-02
- **Portée :**
  - Maquette retenue : la page « V5 · Administration » de la maquette « Onyx · Refonte des paramètres (utilisateur) ».
  - Coquille : `widgets/settings_page.dart` (`SettingsPage.fill`, `SettingsPageFrame.embedded`, `SettingsInlineTabs`), `widgets/settings_card.dart` (`SettingsDensity`, `SettingsCardColumns`), `widgets/settings_category_body.dart`, `settings_categories.dart` (`SettingsCategory.anchors`), `settings_search.dart`.
  - Pages : `pages/dashboard_page.dart`, `pages/activity_page.dart`, `pages/stats_page.dart`, `pages/users_page.dart`, `pages/library_page.dart`, `pages/server_page.dart` (nouvelle), et `widgets/admin/`, `widgets/libraries_group.dart`, `playback_logs_screen.dart` (`PlaybackLogsScreen.panel`), `user_admin_actions.dart`.
  - Hors portée : `pages/storage_page.dart`, en refonte par Fytroz.

## Contexte

L'ADR 2026-12-01-tsuky-parametres-en-cartes avait laissé les pages d'administration dans leur colonne de 860 px « en attendant leur propre refonte ». Sur un écran de bureau, on y lisait un tableau de bord, un historique ou une liste de comptes dans une bande étroite, entre de grandes marges, sous un titre de 28 px et un paragraphe d'introduction. Le Serveur cachait cinq pages courtes derrière cinq onglets.

## Décision

1. **Une page d'administration prend toute la largeur** à côté de la navigation (`SettingsPage(fill: true)`) : 20 px de marge, 12 px entre les cartes (`kSettingsDenseCardGap`, transmis par `SettingsDensity` à `SettingsCard`, `SettingsCardRow` et `StatGrid`). Les pages de l'utilisateur gardent leurs 20 px d'écart et leur largeur bornée.
2. **Son en-tête tient sur une ligne** : le titre, les onglets de la catégorie au bout du titre (sans le filet, `SettingsInlineTabs`), puis la commande de la page et ses actions à droite. La phrase d'introduction ne s'affiche plus sur un écran large ; un téléphone la garde.
3. **Le Serveur est une seule page de cartes**, sans onglets (`ServerPage`) : les services dans une colonne, la sécurité, les journaux, le message à tous et les serveurs liés dans l'autre. Chaque partie reste sa propre page, qui charge et enregistre seule, montée sans en-tête par `SettingsPageFrame.embedded`. Leurs anciennes adresses restent valables (`SettingsCategory.anchors`) : un lien ou une recherche vers « Sécurité » ouvre le Serveur.
4. **Des cartes de hauteurs très différentes vont en colonnes** (`SettingsCardColumns`), qui s'empilent chacune à sa hauteur, plutôt qu'en rangées à la hauteur de la plus haute, qui laissaient de grands vides.
5. **Activité** : une rangée de cinq chiffres, les lectures en cours à côté de la carte du serveur, l'activité récente à côté de « À traiter » (demandes d'accès, médias à vérifier, invitations qui expirent), qui ouvre la page concernée. **Historique** : sur un écran de bureau, un tableau avec un journal de la lecture choisie à côté (`PlaybackLogsScreen.panel`) ; le filtre par compte passe en segments. **Statistiques** : la période et le compte au bout du titre, les deux graphiques côte à côte, puis trois colonnes.
6. **Utilisateurs** : sur un écran de bureau, la liste des comptes, la fiche du compte choisi (ses droits en interrupteurs qu'on enregistre sur place, ses actions, ses appareils), puis les demandes d'accès et les invitations (depuis le 2027-01-02, sous la liste des comptes et non plus dans une troisième colonne, presque vide). Les actions de compte vivent dans un seul mixin (`UserAdminActions`), partagé avec la liste d'un téléphone.
7. **Bibliothèque** : les dossiers en tuiles, les médias à vérifier montrés sur la page (les cinq premiers de la file, la correction reste dans `MediaReviewScreen`), l'analyse et la maintenance dans la colonne d'à côté.
8. **Sur un téléviseur et un téléphone, rien ne change de forme** : les colonnes s'empilent dans l'ordre, l'historique et les comptes gardent leurs lignes, le tableau et la fiche ne s'affichent qu'à la souris. Depuis le 2027-01-02, les comptes d'un téléphone ont une page chacun (ADR 2027-01-02-fytroz-une-fiche-par-compte-sur-telephone).

## Conséquences

- Contredit le point 2 de l'ADR 2026-12-01-tsuky-parametres-en-cartes pour les pages d'administration : elles n'ont plus de largeur maximale.
- Le Stockage garde sa mise en page, en attendant sa refonte : il est le seul onglet d'administration dont l'en-tête n'est pas sur une ligne.
- Les pastilles de compte de la barre latérale de la maquette (demandes, médias à vérifier) ne sont pas faites.
