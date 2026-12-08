# Le centre des serveurs et la partie serveurs du menu du compte

- **Statut :** accepté. Directions « A · Centre des serveurs » et « B · Sélecteur rapide » choisies par
  l'utilisateur parmi trois maquettes (2026-12-08) ; la troisième (« une seule bibliothèque » pour des
  serveurs liés) est écartée. Vérifié par les tests de widgets, pas encore vu sur appareil.
- **Date :** 2026-12-08
- **Portée :**
  - Menu du compte : `widgets/global/account_menu.dart`, `account_menu_panel.dart`,
    `account_menu_choice.dart` (`AccountMenuServer`, `AccountMenuAction.addServer`),
    `account_menu_row.dart` (`AccountMenuRow`, sorti du panneau), `account_menu_servers.dart`.
  - Centre : `screens/settings/servers/` (`ServersCenter`, `ServerList`, `ServerDetail`,
    `ServerActions`, `ServersCenterScreen`), `screens/settings/pages/servers_page.dart`.
  - Partagé : `services/server_status_board.dart`, `widgets/global/server_badge.dart`,
    `screens/auth/switch_account_flow.dart`, `services/server_registry.dart` (`updateUrl`).
  - Retirés : `screens/auth/server_switcher_screen.dart`, `screens/settings/servers_screen.dart`,
    `server_account_tile.dart`, `server_account_subtitle.dart`, et le mode « Gérer » de
    `ServerChoiceCard`.
- **Contredit l'[ADR 2026-11-25](2026-11-25-tsuky-selecteur-serveurs-toujours-accessible.md)** sur
  l'interface de cartes `ServerSwitcherScreen` : elle disparaît. Garde sa règle « Gérer les serveurs
  toujours présent dans le menu du compte » et ses propositions de serveurs pairs à l'ajout.
- **Étend** l'[ADR-0126](0126-le-menu-du-compte-met-les-profils-en-tete.md) (le menu du compte) et
  garde l'[ADR-0013](0013-plusieurs-serveurs-et-demandes-d-acces.md) (un jeton par compte, aucune
  bascule silencieuse au lancement) et l'[ADR-0017](0017-serveurs-lies-et-progression-entre-serveurs.md)
  (les liens sont tenus par les serveurs).

## Contexte

Six endroits touchaient aux serveurs, avec trois dessins. La grille « Quel serveur ? » et la liste de
Paramètres › Serveurs refaisaient chacune renommer, lier, dissocier et retirer, avec le même code copié.
« Actif » et « principal » se confondaient (une coche, une étoile, deux paragraphes d'explication),
« lié » désignait à la fois le partage de progression d'un utilisateur et l'autorisation d'un
administrateur, aucun écran ne disait si un serveur répondait avant qu'on clique, et changer l'adresse
n'existait que pour le serveur actif.

## Décision

1. **La partie serveurs du menu du compte.** Sous la rangée de profils, la légende « Maison · Membre »
   devient une ligne qui se déplie. Repliée à l'ouverture, pour ne pas allonger le menu ; dépliée, elle
   montre les autres serveurs avec leur état (« En ligne · 48 ms », « Hors ligne »), les demandes en
   attente, « Ajouter un serveur » et « Gérer les serveurs ». Un serveur s'ouvre d'un geste, par
   « Qui regarde ? » s'il y a plusieurs personnes.
2. **Le centre des serveurs** remplace la grille et la liste : à gauche les serveurs de l'appareil puis
   ce qui reste « à finir » (demandes, serveurs liés pas encore ouverts ici) ; à droite la fiche du
   serveur choisi : état et version, adresse (modifiable pour chacun), « Ouvrir Onyx sur ce serveur »,
   profils de l'appareil, progression partagée, retrait. Sur un téléphone et un téléviseur, la fiche
   s'ouvre en page, pour que Haut et Bas suivent les réglages dans l'ordre (ADR-0121). « Gérer les
   serveurs » ouvre le même centre que Paramètres › Serveurs.
3. **Les mots.** « Serveur principal » devient « Ouvrir Onyx sur ce serveur » ; « Lier un compte »
   devient « Progression partagée ». La page d'administration « Serveurs liés » garde son nom.
4. **Un tableau d'états** (`ServerStatusBoard`) sonde `/api/ping` de chaque serveur, à la demande d'un
   écran et pas plus d'une fois par 30 s. `ServerReachability` reste seul juge du serveur actif.
5. **Un seul chemin de bascule** (`switchToAccount`) : il demande le code d'un profil protégé, que la
   pastille du menu sautait, et propose « Revenir » après un changement de serveur.
6. **Changer l'adresse d'un serveur inactif ne bascule plus dessus** : `ServerRegistry.updateUrl`
   rendait toujours actif le compte déplacé.

### Écarté

- **C · une identité, une bibliothèque** : réunir les serveurs liés en une seule bibliothèque. Refusé
  par l'utilisateur.
- **Une pastille de serveur séparée de l'avatar** : deux boutons pour le même menu.
- **Ctrl 1, Ctrl 2 pour changer de serveur** (maquette B) : la refonte du focus interdit les
  gestionnaires globaux de touches (ADR-0110).
- **Plusieurs adresses par serveur** (maquette A) : demande un changement du carnet et du choix
  d'adresse au lancement ; à reprendre à part.

## Conséquences

- Les actions sur un serveur n'existent qu'une fois, dans `ServerActions`.
- Le centre sonde chaque serveur du carnet à l'ouverture : quelques requêtes `/api/ping` de plus,
  uniquement quand l'écran est vu.
- Épinglé par `test/account_menu_test.dart` (partie repliée puis dépliée, choix rendus, parcours à la
  télécommande), `test/servers_center_test.dart` (états, bascule et retour, code d'un profil protégé,
  fiche en page sur écran étroit, serveurs proposés), `test/account_linking_screen_test.dart` (partage
  et dissociation depuis la fiche, serveur lié ailleurs) et `test/server_registry_test.dart` (adresse
  d'un serveur inactif).
