# Les paramètres de l'utilisateur en cartes, sous la barre d'Onyx

- **Statut :** accepté
- **Date :** 2026-12-01
- **Portée :**
  - Maquette retenue : la piste A (« Colonnes ») de la maquette « Onyx · Refonte des paramètres (utilisateur) », page « V3 · piste A affinée ».
  - App : `widgets/global/account_menu.dart`, `screens/settings/settings_screen.dart`, `screens/settings/settings_search.dart`, `screens/settings/widgets/` (`settings_card.dart`, `settings_segmented.dart`, `settings_choice_tile.dart`, `settings_switch_theme.dart`, `account_profile_card.dart`, `settings_ui.dart`, `settings_tile.dart`, `settings_page.dart`, `settings_category_body.dart` et les groupes partagés), `screens/settings/pages/` (`account_page.dart`, `my_stats_page.dart`, `playback_page.dart`, `playback_still_watching_group.dart`, `playback_evening_preview.dart`, `device_page.dart`, `downloads_page.dart`, `servers_page.dart`), `l10n/en.dart`.

## Contexte

Les paramètres ne ressemblaient pas au reste de l'app :

1. Ils s'ouvraient par-dessus tout, dans le navigateur racine : la barre d'Onyx disparaissait au profit d'une colonne latérale d'un autre noir (`#0E0E0F`), comme une console à part.
2. Chaque page était une longue colonne : un grand titre, un paragraphe, puis des groupes empilés aux lignes de 72 px chargées d'explications. Sur un écran de bureau, on faisait défiler une bande de 820 px au milieu d'un écran vide.
3. Les choix passaient par des puces Material au voile bleu, et les interrupteurs étaient bleus : l'accent, réservé au focus et à la progression (PROJECT_DESIGN §6), servait de couleur de remplissage.

## Décision

1. **Sur un écran de bureau, les paramètres s'ouvrent sous la barre d'Onyx**, dans le navigateur de la coquille (`shellNavigatorOf`), comme une fiche. Un onglet de la barre ramène où l'on était. Un téléphone les ouvre en plein écran ; un téléviseur, qui n'a pas de navigateur sous sa barre, aussi. « Revoir la présentation » ferme les deux navigateurs.
2. **Une page de l'utilisateur tient dans l'écran.** Ses groupes sont des cartes (`SettingsCard`) posées en rangées (`SettingsCardRow`), toutes à la hauteur de la plus haute de leur rangée, la page large de 1200 px au plus (`SettingsPage.cardsMaxWidth`). Les pages d'administration gardent une colonne de 860 px (`listMaxWidth`) en attendant leur propre refonte.
3. **Sur un téléphone et sur un téléviseur, les cartes s'empilent dans l'ordre.** Au D-pad, Haut et Bas parcourent les réglages sans sauter de colonne (ADR-0121) ; les tests de navigation des paramètres ne changent pas.
4. **L'en-tête d'un groupe est dans sa carte** : une pastille d'icône, le titre, et dessous la portée (`SettingsScope`, ADR-0100) ou une ligne d'explication. Les lignes de réglage n'ont plus d'icône quand la carte en porte une, leurs explications sont raccourcies et elles passent à 56 px.
5. **Les choix sont des segments** (`SettingsSegmented`) : le choix courant éclairé en blanc, au bout de la ligne s'ils y tiennent, dessous sinon. Sur un téléviseur, le segment visé se remplit de blanc (`FocusFill`), et `SettingsChoiceFocus` y fait toujours entrer le focus.
6. **Les interrupteurs des réglages sont blancs** (`SettingsSwitchTheme`), comme le bouton principal ; sur la ligne remplie de blanc par la télécommande, leur piste passe à l'encre.
7. **La barre latérale** prend le noir de la page, porte le profil en haut (le disque de « Qui regarde ? ») et éclaire la page ouverte en blanc. Les onglets d'une catégorie sont du texte souligné d'un trait court, comme ceux de la barre d'Onyx.
8. **Mon compte** s'ouvre sur une carte de profil (changer de profil, voir ses stats) ; **Lecture** finit par une carte qui montre, épisode par épisode, ce que donnent les réglages de séries un soir (`PlaybackEveningPreview`), masquée sur un téléphone et un téléviseur.

### Pourquoi un rendu à deux passes plutôt qu'`IntrinsicHeight`

Les lignes de réglage passent par un `LayoutBuilder`, qui refuse de donner sa hauteur intrinsèque. La rangée mesure donc chaque carte à sa largeur, puis la relance avec la plus grande hauteur **comme minimum, pas comme hauteur imposée** : sous une contrainte serrée, une carte devient une frontière de mise en page, se remesure seule quand son contenu arrive (les appareils connectés, le code à deux étapes) et déborde de la rangée sans qu'elle l'apprenne. `settings_card_row_test.dart` verrouille ce cas.

## Conséquences

- Les groupes partagés (`OtpSecurityGroup`, `OtherDevicesGroup`, `NewEpisodeAlertsGroup`, `AboutGroup`, `ImageCacheGroup`) ont une icône d'en-tête ; les pages d'administration prennent le nouveau dessin des cartes sans changer de mise en page.
- Les tests qui cherchaient une `ChoiceChip` dans un réglage cherchent `SettingsSegmentButton`.
- L'index de recherche des paramètres nomme les nouvelles cartes (« Audio et séries », « Vidéo et réseau », « Session »…).
- Restent à faire : la synchro Emby et les liens de partage sont encore des onglets de Mon compte, pas des cartes de sa page ; l'aperçu de l'affichage de « Cet appareil » et le changement de serveur en cartes de la maquette ne sont pas faits ; l'administration attend sa maquette.
