import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/home_provider.dart';
import '../widgets/admin/media_review_card.dart';
import '../widgets/libraries_group.dart';
import '../widgets/settings_ui.dart';
import '../../../l10n/tr.dart';

/// Les bibliothèques (manage_settings) et l'indexation (manage_library) :
/// déléguer un scan est sans risque, faire lire un autre dossier au serveur ne
/// l'est pas.
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  Future<void> _run(String label, Future<void> Function() action) async {
    try {
      await action();
      if (mounted) showSettingsSnack(context, tr('{0} lancé…', [label]));
    } catch (_) {
      if (mounted) {
        showSettingsSnack(context, tr('Impossible de lancer : {0}', [label]),
            error: true);
      }
    }
  }

  String _progress(int processed, int total, String fallback) =>
      total > 0 ? tr('Progression {0} / {1}', [processed, total]) : fallback;

  Widget _busyOr(bool busy, VoidCallback? onRun) => busy
      ? const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      : TextButton(onPressed: onRun, child: Text(tr('Lancer')));

  @override
  Widget build(BuildContext context) {
    final perms = context.watch<AuthProvider>().permissions;
    final home = context.watch<HomeProvider>();

    final maintenance = _maintenance(home);
    final analysis = SettingsGroup(
      icon: Icons.sync_rounded,
      title: tr('Analyse'),
      children: [
        SettingsTile(
          title: tr('Synchroniser la bibliothèque'),
          subtitle: home.isScanning
              ? tr('Analyse en cours…')
              : tr('Ajouter les nouveaux fichiers et retirer ceux qui '
                  'ont disparu'),
          showChevron: false,
          trailing: _busyOr(
            home.isScanning,
            () => _run(tr('Synchronisation'), home.triggerLibraryScan),
          ),
        ),
      ],
    );

    return SettingsPage(
      fill: true,
      title: tr('Bibliothèque'),
      description:
          tr('Les dossiers que le serveur présente, sous le nom que vous leur '
              'donnez, et les tâches qui tiennent le catalogue à jour.'),
      children: [
        // Les dossiers et ce qui attend une décision à gauche, les tâches du
        // serveur à droite (ADR 2026-12-02-tsuky-administration-pleine-largeur).
        SettingsCardColumns(
          flex: const [2, 1],
          columns: [
            [
              if (perms.manageSettings) const LibrariesGroup(),
              if (perms.manageLibrary) const MediaReviewCard(),
            ],
            if (perms.manageLibrary) [analysis, maintenance],
          ],
        ),
      ],
    );
  }

  Widget _maintenance(HomeProvider home) {
    return SettingsGroup(
      icon: Icons.build_outlined,
      title: tr('Maintenance'),
      footer: tr('Ces tâches tournent en arrière-plan sur le serveur ; '
          'vous pouvez quitter cette page.'),
      children: [
        SettingsTile(
          title: tr('Compléter les affiches et résumés'),
          subtitle: home.isBackfillingMetadata
              ? tr('Récupération depuis TMDB…')
              : tr('Récupérer ce qui manque depuis TMDB'),
          showChevron: false,
          trailing: _busyOr(
            home.isBackfillingMetadata,
            () => _run(
                tr('Mise à jour des affiches'), home.triggerMetadataBackfill),
          ),
        ),
        SettingsTile(
          title: tr('Réidentifier tout le catalogue'),
          subtitle: home.isRedetectingAll
              ? _progress(home.redetectAllProgress.processed,
                  home.redetectAllProgress.total, tr('Réidentification…'))
              : tr('Refaire la correspondance TMDB de chaque film et série'),
          showChevron: false,
          trailing: _busyOr(
            home.isRedetectingAll,
            () => _run(tr('Réidentification'), home.triggerRedetectAllMatches),
          ),
        ),
        SettingsTile(
          title: tr('Extraire les sous-titres'),
          subtitle: home.isExtractingSubtitles
              ? _progress(home.subtitleStats.processed,
                  home.subtitleStats.total, tr('Extraction…'))
              : tr('Préparer les pistes intégrées pour une lecture immédiate'),
          showChevron: false,
          trailing: _busyOr(
            home.isExtractingSubtitles,
            () => _run(
                tr('Extraction des sous-titres'), home.triggerSubtitleExtract),
          ),
        ),
      ],
    );
  }
}
