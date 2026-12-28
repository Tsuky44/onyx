import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../widgets/settings_ui.dart';
import '../widgets/tonight_settings.dart';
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
/// on n'en garde que les cartes ([SettingsPageFrame.embedded]). Deux colonnes
/// de même largeur, chacune nommée : à gauche ce que le serveur va chercher
/// dehors avec une clé (métadonnées, demandes, assistant), à droite ce qu'il
/// règle chez lui pour ses comptes (sécurité, journaux, message, serveurs
/// liés).
class ServerPage extends StatelessWidget {
  const ServerPage({super.key});

  static Widget _embed(Widget page) => SettingsPageFrame.embedded(child: page);

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      fill: true,
      title: tr('Serveur'),
      description: tr('Ce que le serveur règle pour tous ses comptes : les '
          'services et API d’un côté, les comptes et l’administration de '
          'l’autre.'),
      children: [
        SettingsCardColumns(
          columns: [
            [
              _ColumnTitle(tr('Services et API')),
              _embed(const IntegrationsPage()),
              _embed(const ListAssistantPage()),
            ],
            [
              _ColumnTitle(tr('Comptes et administration')),
              _embed(const SecurityPage()),
              const ServerTonightGroup(),
              _embed(const ServerLogsPage()),
              _embed(const AnnouncementPage()),
              _embed(const LinkedServersPage()),
            ],
          ],
        ),
      ],
    );
  }
}

/// Le nom d'une colonne, au-dessus de ses cartes.
class _ColumnTitle extends StatelessWidget {
  const _ColumnTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Text(
        label.toUpperCase(),
        style: const TextStyle(
          fontSize: AppType.caption,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}
