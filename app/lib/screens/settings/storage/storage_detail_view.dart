import 'dart:async';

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
import 'storage_texts.dart';
import 'storage_toolbar.dart' show storageDangerStyle;

/// Le détail d'un titre : sa fiche, ses saisons, qui le regarde, qui l'a
/// demandé, et sa suppression. Le même contenu dans le volet d'un grand écran
/// et sur l'écran d'un téléphone ou d'un téléviseur.
class StorageDetailView extends StatefulWidget {
  const StorageDetailView({
    super.key,
    required this.item,
    required this.requestsAvailable,
    required this.trackingChoice,
    required this.delete,
    required this.onDeleted,
    required this.onSeasonDeleted,
    required this.onFailed,
    required this.background,
  });

  final StorageItem item;
  final bool requestsAvailable;
  final bool trackingChoice;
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

  @override
  void initState() {
    super.initState();
    _media = MediaDetailsCache.peek(widget.item.id);
    unawaited(reload());
    unawaited(_loadMedia());
  }

  @override
  void didUpdateWidget(StorageDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id == widget.item.id) return;
    _details = null;
    _error = null;
    _media = MediaDetailsCache.peek(widget.item.id);
    unawaited(reload());
    unawaited(_loadMedia());
  }

  /// Relit le détail. Une réponse d'un autre titre, ou dépassée, est ignorée.
  Future<void> reload() async {
    final request = ++_request;
    final id = widget.item.id;
    try {
      final details =
          await context.read<ApiClient>().getAdminStorageDetails(id);
      if (!mounted || request != _request) return;
      setState(() {
        _details = details;
        _error = null;
      });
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
    try {
      final media = await MediaDetailsCache.load(context.read<ApiClient>(), id);
      if (!mounted || widget.item.id != id) return;
      setState(() => _media = media);
    } catch (error) {
      // La fiche s'en passe : elle a déjà ce que dit le stockage.
      debugPrint('StorageDetailView: fiche $id indisponible ($error)');
    }
  }

  /// Une saison supprimée change le poids de la série : la somme des saisons
  /// restantes est plus juste que la ligne d'où l'on vient.
  int get _size {
    final details = _details;
    if (details == null || !details.isShow) return widget.item.size;
    return details.seasons.fold<int>(0, (sum, s) => sum + s.size);
  }

  Future<void> _delete({StorageSeason? season}) async {
    final report = await confirmStorageDelete(
      context,
      item: widget.item,
      season: season,
      size: season?.size ?? _size,
      trackingChoice: widget.trackingChoice,
      delete: widget.delete,
      onFailed: widget.onFailed,
    );
    if (report == null || !mounted) return;
    showOnyxToast(context, storageDeletedText(report));
    if (season == null) {
      widget.onDeleted();
      return;
    }
    widget.onSeasonDeleted();
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final details = _details;
    final error = _error;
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
              child: FilledButton.icon(
                style: storageDangerStyle(),
                onPressed: () => unawaited(_delete()),
                icon: const Icon(AppIcons.delete, size: 18),
                label: Text(item.isShow
                    ? tr('Supprimer toute la série')
                    : tr('Supprimer le film')),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
