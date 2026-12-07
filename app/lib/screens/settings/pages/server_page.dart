import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../widgets/settings_ui.dart';
import 'announcement_page.dart';
import 'integrations_page.dart';
import 'linked_servers_page.dart';
import 'list_assistant_page.dart';
import 'security_page.dart';
import 'server_logs_page.dart';

/// Tout ce que le serveur règle pour l'ensemble de ses comptes, sur une seule
/// page de cartes plutôt que derrière cinq onglets qu'on ouvrait un par un
/// (ADR 2026-12-02-tsuky-administration-pleine-largeur).
///
/// Chaque partie reste sa propre page, qui charge et enregistre seule : ici,
/// on n'en garde que les cartes ([SettingsPageFrame.embedded]). Les services
/// sont de longs formulaires ; la sécurité, les journaux, le message,
/// l'assistant de liste et les serveurs liés tiennent ensemble dans la colonne
/// d'à côté.
class ServerPage extends StatelessWidget {
  const ServerPage({super.key});

  static Widget _embed(Widget page) => SettingsPageFrame.embedded(child: page);

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      fill: true,
      title: tr('Serveur'),
      description: tr('Ce que le serveur règle pour tous ses comptes : '
          'services, sécurité, journaux, message à tous, serveurs liés.'),
      children: [
        SettingsCardColumns(
          columns: [
            [_embed(const IntegrationsPage())],
            [
              _embed(const SecurityPage()),
              _embed(const ServerLogsPage()),
              _embed(const AnnouncementPage()),
              _embed(const ListAssistantPage()),
              _embed(const LinkedServersPage()),
            ],
          ],
        ),
      ],
    );
  }
}
