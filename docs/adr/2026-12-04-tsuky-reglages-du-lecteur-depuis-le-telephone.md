# Les réglages du lecteur se changent depuis le téléphone

- **Statut :** accepté.
- **Date :** 2026-12-04
- **Portée :** le contrat de la télécommande (`server/remotecast/commands.go`,
  `remotecast.go`, `server/handlers/remote_state.go`, `remote_control.go`,
  `contract/remote_state.json`, `contract/remote_inbox.json`), côté app
  `models/remote_state.dart`, `models/remote_control.dart`,
  `services/remote_session.dart`, `services/remote_control_inbox.dart`, dans le
  lecteur `hooks/remote_player_settings.dart` et
  `player_screen_remote_link.dart`, et la télécommande plein écran
  (`screens/remote/tv_remote_screen.dart`, `tv_remote_parts.dart`,
  `tv_remote_settings.dart`). Prolonge
  `2026-12-03-tsuky-le-telephone-pilote-la-tele.md`.

## Contexte

La télécommande du téléphone ne savait changer que les pistes audio et les
sous-titres. La qualité, la vitesse de lecture, le cadrage de l'image et la
minuterie de veille, eux, ne se réglaient que depuis le menu à roue crantée du
lecteur de la télé. Demande de l'utilisateur, avec une maquette validée le
2026-12-04 : un onglet « Paramètres » sur la télécommande, qui réunit tout ce
que ce menu propose, la qualité en tête.

L'écran de la télécommande, lui, était jugé « pas vraiment intégré à l'app » :
une grande affiche puis une rangée de boutons à contour en vrac.

## Décision

**Un seul ordre générique, `set_setting`**, plutôt qu'un ordre par réglage. Il
porte le réglage (`setting` : `quality`, `speed`, `display`, `sleep`) et le
choix dans le champ `track` déjà existant, avec la même forme d'identifiant
court (`remotecast.ValidTrack`). Le serveur refuse un réglage inconnu.

**L'état publié par la télé gagne `settings`** : pour chaque réglage, la liste
de ses choix, avec leur libellé, une ligne de détail facultative (`detail`,
ajoutée aussi aux pistes) et le choix coché. Chaque réglage figure au plus une
fois. C'est la télé qui dit ce qu'elle propose, dans l'ordre de son menu :
le téléphone n'invente aucun choix qu'elle ne saurait appliquer. Il ne
traduit que les titres des réglages, d'après la clé.

**Côté télé, le menu reste la référence.** `remote_player_settings.dart`
décrit chaque réglage comme le menu le liste, et transforme un identifiant
reçu en l'appel que ferait ce menu (`chooseQuality`, `chooseAutoQuality`,
`_setPlaybackRate`, `_updateDisplayMode`, `SleepTimer`). Un identifiant qui ne
désigne plus rien (le titre a changé entre-temps) ne fait rien.

**Le téléphone coche tout de suite** le choix envoyé (état supposé de
`RemoteSession`, comme pour la pause), avant que la télé ne le confirme.

**L'écran de la télécommande est refait** d'après la maquette : l'appareil
piloté en pastille qui ouvre « Piloter un appareil », l'image large du titre
(celle de sa fiche, demandée une fois par titre ; l'affiche à défaut) avec
« Passer l'intro » posé dessus, les commandes autour d'un gros bouton
lecture/pause, puis deux onglets, « À suivre » (séries seulement) et
« Paramètres ». « Reprendre sur ce téléphone » reste en bas ; « Voir la fiche »
et « Arrêter la lecture » passent dans le menu ⋯.

## Conséquences

- Un nouveau réglage du menu du lecteur demande une clé de plus dans
  `remotecast.ValidSetting` et `RemoteSettingKey`, une description et son
  chemin inverse dans `remote_player_settings.dart`. L'écran du téléphone
  l'affiche sans autre changement.
- Une télé plus ancienne n'annonce pas `settings` : l'onglet n'y montre que
  l'audio et les sous-titres. Un téléphone plus ancien ignore le champ.
- Les libellés des choix sont dans la langue de la télé, comme ceux des
  pistes ; les titres des réglages, dans celle du téléphone.
