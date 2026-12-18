import '../../models/offline_download.dart';

/// Les entrées du plus récent au plus ancien, les transferts en cours d'abord :
/// c'est l'ordre dans lequel l'écran les affiche.
List<OfflineDownload> sortedDownloads(Iterable<OfflineDownload> entries) =>
    entries.toList()
      ..sort((a, b) {
        final rank = _statusRank(a.status).compareTo(_statusRank(b.status));
        return rank != 0 ? rank : b.addedAt.compareTo(a.addedAt);
      });

int _statusRank(DownloadStatus status) => switch (status) {
      DownloadStatus.downloading => 0,
      DownloadStatus.queued => 1,
      DownloadStatus.failed => 2,
      DownloadStatus.paused => 3,
      DownloadStatus.completed => 4,
    };
