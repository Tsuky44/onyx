import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/media.dart';
import '../../../services/client_identity.dart';
import '../../../services/download_manager.dart';
import '../../../services/notices/notices.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/app_platform.dart';
import '../../../utils/format.dart';
import 'settings_card.dart';

/// Le haut de « Cet appareil » : de quel appareil on parle, et ce qu'il
/// garde hors ligne, en un chiffre qu'on lit de loin.
///
/// La place prise était le haut de « Téléchargements et stockage » ; les deux
/// pages n'en font plus qu'une (ADR
/// 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur), et l'appareil
/// dont elles parlent est nommé une fois, ici.
class DeviceSummaryCard extends StatelessWidget {
  const DeviceSummaryCard({super.key, required this.storage});

  /// Faux là où l'appareil ne garde rien hors ligne : un navigateur, une
  /// Apple TV.
  final bool storage;

  @override
  Widget build(BuildContext context) {
    final identity = _Identity();
    return SettingsCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: !storage
          ? identity
          : LayoutBuilder(builder: (context, constraints) {
              const offline = _OfflineStorage();
              if (constraints.maxWidth < 760) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [identity, const SizedBox(height: 16), offline],
                );
              }
              return Row(
                children: [
                  SizedBox(width: 320, child: identity),
                  Container(
                    width: 1,
                    height: 52,
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    color: AppColors.textPrimary.withValues(alpha: 0.08),
                  ),
                  const Expanded(child: offline),
                ],
              );
            }),
    );
  }
}

class _Identity extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final icon = TvMode.isTv
        ? AppIcons.television
        : (AppPlatform.isDesktop || AppPlatform.isWeb)
            ? AppIcons.computer
            : AppIcons.phone;
    final version = ClientIdentity.version;
    return Row(
      children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, size: 26, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ClientIdentity.deviceName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.title3,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                version.isEmpty
                    ? ClientIdentity.platform
                    : tr('{0} · Onyx {1}', [ClientIdentity.platform, version]),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.footnote,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// La place prise hors ligne, sa répartition entre épisodes et films, et de
/// quoi retirer ce qu'on a déjà vu.
class _OfflineStorage extends StatelessWidget {
  const _OfflineStorage();

  @override
  Widget build(BuildContext context) {
    final manager = context.watch<DownloadManager>();
    final downloads = manager.downloads;
    final count = downloads.length;
    var episodes = 0;
    var movies = 0;
    for (final download in downloads) {
      if (download.type == MediaType.episode) {
        episodes += download.bytesReceived;
      } else {
        movies += download.bytesReceived;
      }
    }
    final total = episodes + movies;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  Text(
                    formatBytes(manager.totalBytesOnDisk),
                    style: const TextStyle(
                      fontSize: AppType.title1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      count == 0
                          ? tr('Rien de gardé hors ligne pour l’instant.')
                          : tr(
                              '{0} média{1} gardé{2} hors ligne sur cet '
                              'appareil',
                              [
                                  count,
                                  count > 1 ? 's' : '',
                                  count > 1 ? 's' : ''
                                ]),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.subhead,
                      ),
                    ),
                  ),
                ],
              ),
              if (total > 0) ...[
                const SizedBox(height: 10),
                _SplitBar(episodes: episodes, movies: movies),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 20,
                  runSpacing: 4,
                  children: [
                    if (episodes > 0)
                      _Legend(
                        color: AppColors.primary,
                        label: tr('Épisodes · {0}', [formatBytes(episodes)]),
                      ),
                    if (movies > 0)
                      _Legend(
                        color: AppColors.accentMuted,
                        label: tr('Films · {0}', [formatBytes(movies)]),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (count > 0) ...[
          const SizedBox(width: 16),
          OutlinedButton(
            onPressed: () => _deleteWatched(manager),
            child: Text(tr('Retirer les vus')),
          ),
        ],
      ],
    );
  }

  Future<void> _deleteWatched(DownloadManager manager) async {
    final deleted = await manager.deleteWatched();
    Notices.confirm(deleted == 0
        ? tr('Aucun média vu à retirer')
        : tr('{0} média{1}',
            [deleted, deleted > 1 ? tr('s supprimés') : tr(' supprimé')]));
  }
}

class _SplitBar extends StatelessWidget {
  const _SplitBar({required this.episodes, required this.movies});

  final int episodes;
  final int movies;

  @override
  Widget build(BuildContext context) {
    // Des parts entières : un film de 300 Mo à côté de 40 Go d'épisodes
    // garde un trait visible.
    final total = episodes + movies;
    int part(int bytes) =>
        bytes == 0 ? 0 : (bytes * 1000 / total).round().clamp(10, 1000);
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: 10,
        child: Row(
          children: [
            if (episodes > 0)
              Expanded(
                flex: part(episodes),
                child: const ColoredBox(color: AppColors.primary),
              ),
            if (episodes > 0 && movies > 0)
              const SizedBox(
                width: 2,
                child: ColoredBox(color: AppColors.surface),
              ),
            if (movies > 0)
              Expanded(
                flex: part(movies),
                child: const ColoredBox(color: AppColors.accentMuted),
              ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppType.footnote,
          ),
        ),
      ],
    );
  }
}
