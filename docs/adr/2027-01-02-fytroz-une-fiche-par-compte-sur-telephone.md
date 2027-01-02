# Une fiche par compte sur un téléphone

- **Statut :** accepté
- **Date :** 2027-01-02
- **Portée :** `pages/users_page.dart`, `pages/access_page.dart`, `settings_categories.dart`, `settings_sections.dart` (`access`), `widgets/settings_category_body.dart`, `widgets/settings_labeled_group.dart`, `widgets/admin/phone_accounts.dart`, `widgets/admin/user_account_page.dart`, `widgets/admin/user_devices_page.dart`, `widgets/admin/rights_draft.dart`.

## Contexte

Sur un téléphone, chaque compte portait ses pastilles et un menu de trois points. Faute de place, ils passaient sous le nom, à une hauteur différente d'une ligne à l'autre. Les huit actions d'un compte tenaient dans ce menu, et les demandes d'accès étaient tout en bas, après la liste.

Trois maquettes ont été comparées ; celle qui ouvre une page par compte a été choisie.

## Décision

1. **La liste ne fait qu'ouvrir.** Les comptes sont rangés en Administrateurs, Membres et Enfants ; toute la ligne ouvre la fiche, et il n'y a plus de menu.
2. **La fiche porte tout** : les droits en interrupteurs, puis une ligne par action. Un droit changé attend « Enregistrer », dans une barre qui n'apparaît qu'à ce moment-là. Le reste agit tout de suite, par `UserAdminActions`. Supprimer est dans sa propre carte.
3. **Le détail des droits est caché pour un administrateur**, qui les a tous.
4. **Les demandes et les invitations ont leur onglet**, « Accès », avec le nombre de demandes en attente. `SettingsSection.handheldOnly` le réserve au téléphone ; ailleurs, l'adresse `access` ouvre Comptes, qui les montre déjà.
5. **Une page dit ce qui attend** par une notification (`SettingsSectionCount`) : l'onglet suit ce qu'elle vient de charger ou de traiter.
6. **Les règles d'un brouillon de droits sont à un seul endroit** (`RightsDraft`), pour le téléphone, l'ordinateur et la feuille d'un téléviseur.

## Conséquences

- Contredit le point 8 de l'ADR 2026-12-02-tsuky-administration-pleine-largeur pour les comptes d'un téléphone. Le téléviseur garde sa liste et son menu.
- Quitter la fiche sans enregistrer perd les droits changés, comme changer de compte sur un ordinateur.
- Une fenêtre d'ordinateur étroite (moins de 840 px) prend la forme du téléphone.
