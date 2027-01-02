import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../navigation/detail_flight.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_icons.dart';
import '../../../../widgets/global/onyx_menu.dart';
import '../settings_ui.dart';

/// Le menu de l'Historique, le même en liste et en deux volets.
class HistoryMenu extends StatelessWidget {
  const HistoryMenu({
    super.key,
    required this.userId,
    required this.onReload,
    this.refresh = false,
  });

  /// Le compte filtré : l'export ne prend que ses journaux.
  final int? userId;
  final VoidCallback onReload;

  /// Propose « Actualiser » : à la souris, on ne tire pas la page pour ça.
  final bool refresh;

  Future<void> _clear(BuildContext context) async {
    final api = context.read<ApiClient>();
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Vider l’historique ?'),
      message:
          tr('Toutes les lectures enregistrées et les statistiques qui en '
              'découlent seront effacées, pour tous les utilisateurs. La '
              'progression de lecture n’est pas touchée.'),
      confirmLabel: tr('Vider'),
    );
    if (!confirmed) return;
    try {
      await api.clearPlaybackHistory();
      if (context.mounted) showSettingsSnack(context, tr('Historique vidé.'));
    } catch (e) {
      if (context.mounted) {
        showSettingsSnack(context, settingsErrorText(e, tr('Échec.')),
            error: true);
      }
    }
    if (context.mounted) onReload();
  }

  /// Les journaux de toutes les lectures (ou du compte filtré) en un ZIP.
  ///
  /// `saveFile` couvre les trois cas : téléchargement du navigateur sur le web,
  /// sélecteur d'enregistrement sur desktop, feuille de partage sur mobile.
  Future<void> _export(BuildContext context) async {
    final api = context.read<ApiClient>();
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    try {
      final bytes = await api.downloadPlaybackLogsZip(userId: userId);
      final saved = await FilePicker.saveFile(
        fileName:
            'onyx-journaux-${now.year}-${two(now.month)}-${two(now.day)}.zip',
        bytes: bytes,
        mimeType: 'application/zip',
        dialogTitle: tr('Télécharger tous les journaux'),
      );
      // Un sélecteur fermé sans choix renvoie null : rien à dire.
      if (context.mounted && (saved != null || kIsWeb)) {
        showSettingsSnack(context, tr('Journaux enregistrés.'));
      }
    } catch (e) {
      if (context.mounted) {
        showSettingsSnack(context,
            settingsErrorText(e, tr('Impossible d’exporter les journaux.')),
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return OnyxMenuButton<VoidCallback>(
      tooltip: tr('Plus'),
      icon: AppIcons.more,
      onSelected: (action) => action(),
      items: [
        if (refresh)
          OnyxMenuItem(
            value: onReload,
            icon: AppIcons.refresh,
            label: tr('Actualiser'),
          ),
        OnyxMenuItem(
          value: () => _export(context),
          icon: AppIcons.download,
          label: tr('Télécharger tous les journaux'),
        ),
        OnyxMenuItem(
          value: () => _clear(context),
          icon: AppIcons.delete,
          label: tr('Vider l’historique'),
          destructive: true,
        ),
      ],
    );
  }
}

/// Ouvre la fiche du titre d'une lecture, par-dessus l'Historique : il reste
/// monté dessous, et le retour le retrouve tel quel (filtres, lecture choisie,
/// défilement). Une série s'ouvre sur la saison de l'épisode.
void openHistoryTitle(BuildContext context, PlaybackHistoryEntry entry) {
  openMediaDetail(
    context,
    Media(
      id: entry.titleId,
      type: entry.isEpisode ? MediaType.show : MediaType.movie,
      title: entry.headline,
      duration: 0,
      posterUrl: entry.posterUrl.isEmpty ? null : entry.posterUrl,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    ),
    measureCard: false,
    season: entry.season,
  );
}
