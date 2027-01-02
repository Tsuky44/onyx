import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../tv/tv_mode.dart';
import '../../utils/app_platform.dart';
import 'invitation_link.dart';
import 'pages/access_page.dart';
import 'pages/account_page.dart';
import 'pages/activity_page.dart';
import 'pages/admin_devices_page.dart';
import 'pages/child_page.dart';
import 'pages/dashboard_page.dart';
import 'pages/device_page.dart';
import 'pages/library_page.dart';
import 'pages/my_stats_page.dart';
import 'pages/notification_groups_page.dart';
import 'pages/playback_page.dart';
import 'pages/server_page.dart';
import 'pages/servers_page.dart';
import 'pages/stats_page.dart';
import 'pages/storage_page.dart';
import 'pages/users_page.dart';
import 'settings_sections.dart';
import 'widgets/settings_category_body.dart';
import '../../l10n/tr.dart';

/// Une entrée de la navigation des paramètres.
///
/// Une entrée réunit les pages qu'on cherche au même endroit : on ne fouille
/// pas trois catégories pour trouver où l'on a laissé un réglage qu'on ouvre
/// deux fois par an. Les pages restent séparées dans le code et gardent leur
/// adresse ([SettingsSections]).
class SettingsCategory {
  const SettingsCategory({
    required this.id,
    required this.label,
    required this.icon,
    required this.hint,
    required this.admin,
    required this.sections,
    this.layout = SettingsSectionsLayout.stacked,
    this.anchors = const {},
  });

  final String id;
  final String label;
  final IconData icon;

  /// La ligne sous le libellé dans la liste mobile : ce qu'on y trouve.
  final String hint;
  final bool admin;
  final List<SettingsSection> sections;
  final SettingsSectionsLayout layout;

  /// Les anciennes adresses des parties d'une page qui en réunissait
  /// plusieurs derrière des onglets (Serveur : services, sécurité…), avec leur
  /// libellé : un lien ou une recherche vers l'une ouvre la page qui la porte.
  final Map<String, String> anchors;

  /// Vrai si [sectionId] désigne cette entrée, l'une de ses pages ou l'une de
  /// ses parties.
  bool opens(String sectionId) =>
      sectionId == id ||
      sections.any((s) => s.id == sectionId) ||
      anchors.containsKey(sectionId);

  Widget build(BuildContext context,
          {String? section, ValueChanged<String>? onSection}) =>
      SettingsCategoryBody(
        title: label,
        sections: sections,
        layout: layout,
        initialSection: section,
        onSection: onSection,
      );
}

/// Ce qu'un compte voit dépend de ses droits : une page qu'il ne peut pas
/// utiliser n'est pas grisée, elle est absente, et une catégorie vidée
/// disparaît. Ce qui n'est pas dessiné ne produit pas de 403.
///
/// Les entrées se rangent selon à qui le réglage s'applique (ADR-0100).
/// « Mon espace » : le compte (Mon compte, Mes stats, Mes enfants pour un
/// parent, Lecture), puis ce qui
/// reste sur cet appareil (Cet appareil, qui porte aussi les téléchargements,
/// puis Serveurs).
/// « Administration » : l'activité, les comptes, le catalogue, puis les
/// réglages du serveur lui-même.
///
/// [children] : les profils enfants dont ce compte est un parent
/// ([User.managedChildren]).
List<SettingsCategory> settingsCategoriesFor(
  Permissions p, {
  List<AccountRef> children = const [],
}) {
  // Ouvrir un lien reçu ne demande aucun droit (ADR-0037 §11) ; seul un
  // téléviseur, sans presse-papiers où le recevoir, n'a rien à y faire tant
  // que le compte n'a pas de liens à lui.
  final shares = p.shareMedia || !TvMode.isTv;
  final anyAdmin = p.manageSettings || p.manageLibrary || p.manageUsers;

  final categories = [
    // Le compte réunit ce qui le suit d'un appareil à l'autre : son profil,
    // ses appareils, la progression qu'il reprend d'Emby et les liens qu'il a
    // partagés, sur une seule page de cartes (ADR
    // 2026-12-02-tsuky-mon-compte-et-son-profil) ; la synchro Emby et les
    // liens s'ouvrent en entier depuis leur carte.
    SettingsCategory(
      id: SettingsSections.account,
      label: tr('Mon compte'),
      icon: Icons.person_rounded,
      hint: shares
          ? tr('Profil, notifications, appareils, liens de partage')
          : tr('Profil, notifications, appareils'),
      admin: false,
      sections: [
        SettingsSection(
          id: SettingsSections.account,
          label: tr('Mon compte'),
          builder: (_) => const AccountPage(),
        ),
      ],
    ),
    // Ce que le compte a regardé, pour tout le monde : une entrée à elle
    // plutôt qu'un onglet de Mon compte, qui gère le compte (ADR
    // 2026-11-26-tsuky-statistiques-personnelles).
    SettingsCategory(
      id: SettingsSections.myStats,
      label: tr('Mes stats'),
      icon: Icons.insights_rounded,
      hint: tr('Temps regardé, habitudes, séries, genres'),
      admin: false,
      sections: [
        SettingsSection(
          id: SettingsSections.myStats,
          label: tr('Mes stats'),
          builder: (_) => const MyStatsPage(),
        ),
      ],
    ),
    // Un parent règle ses enfants depuis son propre compte, sans aucun droit
    // d'administration (ADR 2026-12-18-fytroz-la-page-de-l-enfant). Vide, la
    // catégorie disparaît comme les autres.
    SettingsCategory(
      id: SettingsSections.children,
      label: tr('Mes enfants'),
      icon: Icons.child_care_rounded,
      hint: tr('Temps d’écran, titres ajoutés ou cachés, appareils'),
      admin: false,
      layout: SettingsSectionsLayout.tabbed,
      sections: [
        for (final child in children)
          SettingsSection(
            id: SettingsSections.child(child.id),
            label: child.username,
            builder: (_) => ChildSettingsPage(child: child),
          ),
      ],
    ),
    SettingsCategory(
      id: SettingsSections.playback,
      label: tr('Lecture'),
      icon: Icons.play_circle_outline_rounded,
      hint: tr('Langue audio, intros, décodage, qualité'),
      admin: false,
      sections: [
        SettingsSection(
          id: SettingsSections.playback,
          label: tr('Lecture'),
          builder: (_) => const PlaybackPage(),
        ),
      ],
    ),
    // L'affichage, les téléchargements et le stockage ne règlent que cet
    // appareil : une seule entrée, en trois colonnes (ADR
    // 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur). L'adresse de
    // l'ancienne page « Téléchargements et stockage » ouvre celle-ci.
    SettingsCategory(
      id: SettingsSections.device,
      label: tr('Cet appareil'),
      icon: Icons.tune_rounded,
      hint: AppPlatform.isWeb
          ? tr('Langue, affichage, aide')
          : AppPlatform.isTvOS
              ? tr('Langue, affichage, cache des images, aide')
              : tr('Affichage, téléchargements, stockage, aide'),
      admin: false,
      anchors: {
        if (!AppPlatform.isWeb)
          SettingsSections.downloads: tr('Téléchargements et stockage'),
      },
      sections: [
        SettingsSection(
          id: SettingsSections.device,
          label: tr('Cet appareil'),
          builder: (_) => const DevicePage(),
        ),
      ],
    ),
    SettingsCategory(
      id: SettingsSections.servers,
      label: tr('Serveurs'),
      icon: Icons.dns_rounded,
      hint: tr('Serveur actif, adresse, vos autres serveurs'),
      admin: false,
      sections: [
        SettingsSection(
          id: SettingsSections.servers,
          label: tr('Serveurs'),
          builder: (_) => const ServersPage(),
        ),
      ],
    ),
    if (anyAdmin)
      SettingsCategory(
        id: SettingsSections.dashboard,
        label: tr('Activité'),
        icon: Icons.space_dashboard_rounded,
        hint: p.manageUsers
            ? tr('Lectures en cours, historique, statistiques')
            : tr('Lectures en cours, état du serveur'),
        admin: true,
        layout: SettingsSectionsLayout.tabbed,
        sections: [
          SettingsSection(
            id: SettingsSections.dashboard,
            label: tr('Vue d’ensemble'),
            builder: (_) => const DashboardPage(),
          ),
          if (p.manageUsers) ...[
            SettingsSection(
              id: SettingsSections.activity,
              label: tr('Historique'),
              builder: (_) => const ActivityPage(),
            ),
            SettingsSection(
              id: SettingsSections.stats,
              label: tr('Statistiques'),
              builder: (_) => const StatsPage(),
            ),
          ],
        ],
      ),
    SettingsCategory(
      id: SettingsSections.users,
      label: tr('Utilisateurs'),
      icon: Icons.group_rounded,
      hint: tr('Comptes, invitations, appareils'),
      admin: true,
      layout: SettingsSectionsLayout.tabbed,
      // Qui invite sans gérer les comptes n'a que cette partie-là : la page
      // Utilisateurs elle-même.
      anchors: {
        if (p.inviteUsers && !p.manageUsers)
          SettingsSections.access: tr('Accès'),
      },
      sections: [
        if (p.manageUsers || p.inviteUsers)
          SettingsSection(
            id: SettingsSections.users,
            label: tr('Comptes'),
            builder: (_) => const UsersPage(),
            action:
                p.manageUsers ? (_) => const GenerateInvitationButton() : null,
          ),
        // Un onglet sur un téléphone ; ailleurs, sous la liste des comptes.
        if (p.manageUsers)
          SettingsSection(
            id: SettingsSections.access,
            label: tr('Accès'),
            handheldOnly: true,
            builder: (_) => const AccessPage(),
          ),
        if (p.manageUsers)
          SettingsSection(
            id: SettingsSections.devices,
            label: tr('Appareils'),
            builder: (_) => const AdminDevicesPage(),
          ),
      ],
    ),
    // Qui reçoit quoi, groupe par groupe (ADR
    // 2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes).
    SettingsCategory(
      id: SettingsSections.notifications,
      label: tr('Notifications'),
      icon: Icons.notifications_rounded,
      hint: tr('Groupes, notifications de chacun, comptes'),
      admin: true,
      anchors: {
        if (p.manageUsers)
          SettingsSections.notificationGroups: tr('Groupes de notifications'),
      },
      sections: [
        if (p.manageUsers)
          SettingsSection(
            id: SettingsSections.notifications,
            label: tr('Notifications'),
            builder: (_) => const NotificationGroupsPage(),
          ),
      ],
    ),
    SettingsCategory(
      id: SettingsSections.library,
      label: tr('Bibliothèque'),
      icon: Icons.video_library_rounded,
      hint: p.deleteMedia
          ? (p.manageSettings
              ? tr('Dossiers, analyse, stockage')
              : tr('Analyse, stockage'))
          : (p.manageSettings
              ? tr('Dossiers, analyse, maintenance')
              : tr('Analyse, maintenance')),
      admin: true,
      layout: SettingsSectionsLayout.tabbed,
      sections: [
        if (p.manageSettings || p.manageLibrary)
          SettingsSection(
            id: SettingsSections.library,
            label: tr('Bibliothèque'),
            builder: (_) => const LibraryPage(),
          ),
        // Faire de la place (ADR-0115) : la page supprime du disque, elle
        // suit donc delete_media, comme les routes du serveur.
        if (p.deleteMedia)
          SettingsSection(
            id: SettingsSections.storage,
            label: tr('Stockage'),
            builder: (_) => const StoragePage(),
          ),
      ],
    ),
    // Tout ce que le serveur règle pour l'ensemble de ses comptes, qui
    // traînait dans Bibliothèque (clés), Utilisateurs (sécurité, message),
    // Général (journaux) et dans une entrée à part (serveurs liés).
    if (p.manageSettings)
      SettingsCategory(
        id: SettingsSections.server,
        label: tr('Serveur'),
        icon: Icons.settings_applications_rounded,
        hint: tr('Services, assistant, sécurité, journaux, message à tous, '
            'serveurs liés'),
        admin: true,
        // Une seule page de cartes, sans onglets (ADR
        // 2026-12-02-tsuky-administration-pleine-largeur).
        anchors: {
          SettingsSections.integrations: tr('Services'),
          SettingsSections.security: tr('Sécurité'),
          SettingsSections.serverLogs: tr('Journaux'),
          SettingsSections.announcement: tr('Message à tous'),
          SettingsSections.listAssistant: tr('Assistant IA'),
          SettingsSections.linkedServers: tr('Serveurs liés'),
        },
        sections: [
          SettingsSection(
            id: SettingsSections.server,
            label: tr('Serveur'),
            builder: (_) => const ServerPage(),
          ),
        ],
      ),
  ];
  return [
    for (final category in categories)
      if (category.sections.isNotEmpty) category,
  ];
}
