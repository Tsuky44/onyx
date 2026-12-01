import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart' show DioException;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../models/storage_admin.dart';
import '../../../services/api_client.dart';
import '../../../services/media_details_cache.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../widgets/global/onyx_toast.dart';
import '../widgets/settings_ui.dart'
    show BannerTone, SettingsBanner, SettingsLoading, settingsErrorText;
import 'storage_delete_dialog.dart';
import 'storage_detail_header.dart';
import 'storage_detail_sections.dart';
import 'storage_target.dart';
import 'storage_texts.dart';
import 'storage_toolbar.dart' show storageDangerStyle;

/// Lit le détail du titre [id] chez le serveur dont vient la liste.
typedef StorageDetailsReader = Future<StorageDetails> Function(int id);

/// Le détail d'un titre : sa fiche, ses saisons, qui le regarde, qui l'a
/// demandé, et sa suppression. Le même contenu dans le volet d'un grand écran
/// et sur l'écran d'un téléphone ou d'un téléviseur.
class StorageDetailView extends StatefulWidget {
  const StorageDetailView({
    super.key,
    required this.item,
    required this.requestsAvailable,
    required this.trackingChoice,
    required this.read,
    required this.delete,
    required this.onDeleted,
    required this.onSeasonDeleted,
    required this.onFailed,
    required this.background,
    this.blocked,
  });

  /// Pourquoi ce titre ne peut pas être supprimé ; nul, il le peut.
  final String? blocked;
  final StorageItem item;
  final bool requestsAvailable;
  final bool trackingChoice;
  final StorageDetailsReader read;
  final StorageDelete delete;

  /// Le titre n'est plus sur le serveur : supprimé d'ici, ou déjà disparu.
  final VoidCallback onDeleted;
  final VoidCallback onSeasonDeleted;

  /// Une suppression a échoué : la liste a pu changer quand même.
  final VoidCallback onFailed;

  /// Le fond où la vue se pose.
  final Color background;

  @override
  State<StorageDetailView> createState() => StorageDetailViewState();
}

class StorageDetailViewState extends State<StorageDetailView> {
  StorageDetails? _details;
  String? _error;
  MediaDetails? _media;
  int _request = 0;

  /// Le poids des saisons supprimées d'ici, que la ligne compte encore.
  int _removedBytes = 0;

  @override
  void initState() {
    super.initState();
    unawaited(reload());
  }

  @override
  void didUpdateWidget(StorageDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // La ligne a été relue : elle ne compte plus ce qui est parti.
    if (!identical(oldWidget.item, widget.item)) _removedBytes = 0;
    if (oldWidget.item.id == widget.item.id) return;
    _details = null;
    _error = null;
    _media = null;
    unawaited(reload());
  }

  /// Relit le détail. Une réponse d'un autre titre, ou dépassée, est ignorée.
  Future<void> reload() async {
    final request = ++_request;
    final id = widget.item.id;
    try {
      final details = await widget.read(id);
      if (!mounted || request != _request) return;
      setState(() {
        _details = details;
        _error = null;
      });
      // Après le détail seulement : lui vérifie qu'on est toujours chez le
      // serveur de la liste, où ce numéro désigne bien ce titre.
      if (_media == null) unawaited(_loadMedia());
    } catch (error) {
      if (!mounted || request != _request) return;
      // Une série dont on vient de supprimer la dernière saison n'existe plus.
      if (_details != null &&
          error is DioException &&
          error.response?.statusCode == 404) {
        widget.onDeleted();
        return;
      }
      setState(() => _error =
          settingsErrorText(error, tr('Impossible de charger ce titre.')));
    }
  }

  /// La note, les genres et le fond : en plus, jamais attendus.
  Future<void> _loadMedia() async {
    final id = widget.item.id;
    final known = MediaDetailsCache.peek(id);
    if (known != null) setState(() => _media = known);
    try {
      final media = await MediaDetailsCache.load(context.read<ApiClient>(), id);
      if (!mounted || widget.item.id != id) return;
      setState(() => _media = media);
    } catch (error) {
      // La fiche s'en passe : elle a déjà ce que dit le stockage.
      debugPrint('StorageDetailView: fiche $id indisponible ($error)');
    }
  }

  /// Le poids de la ligne, moins ce qu'on vient de supprimer. Pas la somme des
  /// saisons : un épisode peut pendre directement à sa série.
  int get _size => math.max(0, widget.item.size - _removedBytes);

  Future<void> _delete({StorageSeason? season}) async {
    // Pris avant d'attendre : le volet peut se démonter pendant la suppression
    // (fenêtre rétrécie), et ce qui est supprimé doit quitter la liste.
    final messenger = ScaffoldMessenger.of(context);
    final onDeleted = widget.onDeleted;
    final onSeasonDeleted = widget.onSeasonDeleted;
    final report = await confirmStorageDelete(
      context,
      item: widget.item,
      season: season,
      size: season?.size ?? _size,
      trackingChoice: widget.trackingChoice,
      delete: widget.delete,
      blocked: widget.blocked,
      onFailed: widget.onFailed,
    );
    if (report == null) return;
    if (messenger.mounted) {
      showOnyxToastOn(messenger, storageDeletedText(report));
    }
    if (season == null) {
      onDeleted();
      return;
    }
    if (mounted) setState(() => _removedBytes += season.size);
    onSeasonDeleted();
    if (mounted) await reload();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final details = _details;
    final error = _error;
    final blocked = widget.blocked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              StorageDetailHeader(
                item: item,
                size: _size,
                details: details,
                media: _media,
                background: widget.background,
              ),
              // Le volet et l'écran poussé cachent le bandeau de la page, et une
              // infobulle ne se lit ni au doigt ni à la télécommande.
              if (blocked != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                  child: StorageReadable(
                    child: SettingsBanner(blocked, tone: BannerTone.error),
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SettingsBanner(error, tone: BannerTone.error),
                      OutlinedButton.icon(
                        onPressed: () => unawaited(reload()),
                        icon: const Icon(AppIcons.refresh, size: 18),
                        label: Text(tr('Réessayer')),
                      ),
                    ],
                  ),
                ),
              if (details == null && error == null) const SettingsLoading(),
              if (details != null) ...[
                if (details.isShow)
                  StorageSeasons(
                    seasons: details.seasons,
                    blocked: blocked,
                    onDelete: (season) => unawaited(_delete(season: season)),
                  ),
                StorageViewers(details: details),
              ],
              if (widget.requestsAvailable)
                StorageRequests(requests: item.requests),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.glassBorder)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
            child: Align(
              alignment: Alignment.centerRight,
              heightFactor: 1,
              child: StorageBlockedTooltip(
                reason: blocked,
                child: FilledButton.icon(
                  style: storageDangerStyle(),
                  onPressed: blocked == null ? () => unawaited(_delete()) : null,
                  icon: const Icon(AppIcons.delete, size: 18),
                  label: Text(item.isShow
                      ? tr('Supprimer toute la série')
                      : tr('Supprimer le film')),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
