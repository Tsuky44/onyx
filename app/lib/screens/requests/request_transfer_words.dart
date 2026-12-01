import '../../l10n/tr.dart';
import '../../models/request_transfer.dart';
import '../../utils/format.dart';

/// Ce qu'une release a à dire là où elle en est : le nom de son étape, ses
/// chiffres, et le fichier en cours ou la raison d'un blocage.
typedef RequestTransferText = ({
  String label,
  List<String> details,
  String? note,
});

/// Les mots du suivi d'une release, dans la langue de l'app. MediaHub envoie
/// des étapes et des nombres bruts ; c'est ici qu'ils deviennent des phrases
/// (les mêmes que dans MediaHub, qui écrit les siennes de son côté).
abstract final class RequestTransferWords {
  /// Au-delà, une copie qui n'écrit rien est dite figée (le seuil de sorraa).
  static const int copyStuckSeconds = 15;

  /// « S02E05 », « Saison 2 », ou rien pour un film.
  static String? unit(RequestTransfer transfer) =>
      unitLabel(transfer.season, transfer.episode);

  /// Le même libellé pour une release arrivée.
  static String? unitLabel(int? season, int? episode) {
    if (season == null) return null;
    if (episode == null) return tr('Saison {0}', [season]);
    String two(int n) => n.toString().padLeft(2, '0');
    return 'S${two(season)}E${two(episode)}';
  }

  /// Une durée courte, à la seconde près sous la minute.
  static String span(int seconds) {
    final total = seconds < 0 ? 0 : seconds;
    if (total < 60) return tr('{0} s', [total]);
    if (total < 3600) return tr('{0} min', [total ~/ 60]);
    return tr('{0}h {1}min', [total ~/ 3600, (total % 3600) ~/ 60]);
  }

  /// Une durée à la seconde près, pour un récap : « 42 s », « 1 min 32 s »,
  /// « 2h 5min ».
  static String exactSpan(int seconds) {
    final total = seconds < 0 ? 0 : seconds;
    if (total < 60) return tr('{0} s', [total]);
    if (total < 3600) {
      final rest = total % 60;
      return rest == 0
          ? tr('{0} min', [total ~/ 60])
          : tr('{0} min {1} s', [total ~/ 60, rest]);
    }
    return tr('{0}h {1}min', [total ~/ 3600, (total % 3600) ~/ 60]);
  }

  /// D'où vient la release et qui la télécharge : « Indexeur • client ».
  static String? origin(RequestTransfer transfer) => _origin(
      transfer.download.indexer,
      transfer.download.client,
      transfer.download.protocol);

  /// De même pour une release arrivée.
  static String? finishedOrigin(RequestFinishedTransfer finished) =>
      _origin(finished.indexer, finished.client, finished.protocol);

  static String? _origin(String? indexer, String? client, String? protocol) {
    final parts = [indexer, client, protocol].whereType<String>().toList();
    return parts.isEmpty ? null : parts.join(' • ');
  }

  /// Le récap d'une release arrivée : le temps mis à chaque étape, puis en
  /// tout. Quand la fin du téléchargement n'a pas été vue passer,
  /// téléchargement et import sont dits ensemble.
  static List<String> recap(RequestFinishedTransfer finished) =>
      recapOf(finished.recap);

  /// Les mêmes mots pour un récap seul : la fiche et la carte de « Mes
  /// demandes » disent les mêmes durées.
  static List<String> recapOf(RequestTransferRecap times) {
    final wait = times.waitSeconds;
    final download = times.downloadSeconds;
    final importing = times.importSeconds;
    return [
      if (wait != null) tr('Attente {0}', [exactSpan(wait)]),
      if (download != null && importing != null) ...[
        tr('Téléchargement {0}', [exactSpan(download)]),
        tr('Import {0}', [exactSpan(importing)]),
      ] else
        tr('Téléchargement et import {0}', [exactSpan(times.transferSeconds)]),
      tr('Total {0}', [exactSpan(times.totalSeconds)]),
    ];
  }

  /// « Arrivé à 00:22 », « hier » quand minuit est passé depuis, avec la
  /// taille. Null quand l'heure d'arrivée manque.
  static String? arrived(RequestFinishedTransfer finished, {DateTime? now}) {
    final at = _arrivedAt(finished.importedAt, now);
    if (at == null) return null;
    return [
      at,
      if (finished.size > 0) formatBytes(finished.size),
    ].join(' • ');
  }

  /// Ce qui vient d'arriver d'un titre, pour la carte de sa demande : quand,
  /// combien de releases s'il y en a plusieurs, puis le temps mis.
  static List<String> arrival(RequestArrival summary, {DateTime? now}) => [
        if (_arrivedAt(summary.importedAt, now) case final at?) at,
        if (summary.count > 1)
          trPlural(summary.count, '{0} release', '{0} releases'),
        // Un récap vide (compagnon bancal) ne s'écrit pas « Total 0 s ».
        if (summary.recap.totalSeconds > 0) ...recapOf(summary.recap),
      ];

  /// « Arrivé à 00:22 », « hier » quand minuit est passé depuis.
  static String? _arrivedAt(DateTime? importedAt, DateTime? now) {
    final at = importedAt?.toLocal();
    if (at == null) return null;
    final today = (now ?? DateTime.now()).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final clock = '${two(at.hour)}:${two(at.minute)}';
    final sameDay =
        at.year == today.year && at.month == today.month && at.day == today.day;
    return sameDay
        ? tr('Arrivé à {0}', [clock])
        : tr('Arrivé hier à {0}', [clock]);
  }

  static String? _clientDetail(String? detail) => switch (detail) {
        'metadata' => tr('Récupération des métadonnées'),
        'checking' => tr('Vérification des fichiers'),
        'allocating' => tr('Réservation de l’espace disque'),
        'moving' => tr('Déplacement des fichiers'),
        'error' => tr('Arrêté sur une erreur'),
        _ => null,
      };

  static String _label(RequestTransfer transfer) {
    final detail = _clientDetail(transfer.download.clientDetail);
    switch (transfer.stage) {
      case 'sent':
        return tr('Envoyé au client');
      case 'queued':
        return detail ?? tr('En file d’attente');
      case 'downloading':
        return detail ?? tr('Téléchargement');
      case 'stalled':
        return tr('Bloqué');
      case 'paused':
        return transfer.download.clientDetail == 'error'
            ? tr('Arrêté sur une erreur')
            : tr('En pause');
      case 'import_waiting':
        return tr('En attente d’import');
      case 'importing':
        final job = transfer.importJob;
        final idle = job?.idleSeconds ?? 0;
        return switch (job?.step) {
          'preparing' => tr('Préparation de l’import'),
          'copying' =>
            idle >= copyStuckSeconds ? tr('Copie figée') : tr('Copie'),
          'flushing' => tr('Écriture sur le disque'),
          'finishing' => tr('Finalisation'),
          _ => tr('Import en cours'),
        };
      case 'import_retrying':
        return tr('Nouvel essai d’import prévu');
      case 'import_unplanned':
        return tr('Import non planifié');
      case 'import_failed':
        return tr('Import échoué');
      case 'failed':
        return tr('Téléchargement échoué');
      case 'missing':
        return tr('Disparu du client');
    }
    // Une étape que cette version ne connaît pas : celle du parcours suffit.
    return transfer.step == RequestTransferStep.importing
        ? tr('Import en cours')
        : tr('Téléchargement');
  }

  /// [now] est l'heure de qui regarde : « rien reçu depuis 12 min ».
  static RequestTransferText of(RequestTransfer transfer, {DateTime? now}) {
    final download = transfer.download;
    final job = transfer.importJob;
    final percent = tr('{0} %', [transfer.progress.round()]);
    final details = <String>[];
    String? note;

    switch (transfer.stage) {
      case 'sent':
      case 'queued':
        final client = download.client;
        if (client != null) details.add(tr('dans {0}', [client]));
        if (download.size > 0) details.add(formatBytes(download.size));
      case 'downloading':
        details.add(percent);
        if (download.speed > 0) {
          details.add(tr('{0}/s', [formatBytes(download.speed)]));
        }
        if (download.sizeLeft > 0) {
          details.add(tr('reste {0}', [formatBytes(download.sizeLeft)]));
        }
        final eta = download.etaSeconds;
        details.add(eta == null
            ? tr('durée inconnue')
            : tr('{0} restant', [span(eta)]));
        final seeds = download.seeds;
        if (seeds != null) {
          details.add(trPlural(seeds, '{0} source', '{0} sources'));
        }
      case 'stalled':
        details.add(percent);
        final last = download.lastActivityAt;
        if (last != null) {
          final quiet = (now ?? DateTime.now()).difference(last).inSeconds;
          if (quiet >= 60) {
            details.add(tr('rien reçu depuis {0}', [span(quiet)]));
          }
        }
        final seeds = download.seeds;
        final swarm = download.swarmSeeds;
        if (seeds != null && swarm != null) {
          details.add(seeds == 0 && swarm == 0
              ? tr('aucune source')
              : tr('{0} sur {1} sources connectées', [seeds, swarm]));
        }
        final availability = download.availability;
        if (availability != null && availability < 1) {
          details.add(tr('{0} % de la release chez les pairs',
              [(availability * 100).round()]));
        }
      case 'paused':
        details.add(percent);
        final client = download.client;
        if (client != null) details.add(tr('dans {0}', [client]));
        if (download.clientDetail == 'error') {
          note = tr(
              'Le client a arrêté le téléchargement de lui-même (disque plein le plus souvent).');
        }
      case 'import_waiting':
        details.add(tr('le téléchargement est terminé'));
        if (download.size > 0) details.add(formatBytes(download.size));
      case 'importing':
        if (job != null && job.files > 0) {
          details.add(percent);
          details
              .add(tr('{0} sur {1} fichiers copiés', [job.filesDone, job.files]));
          details.add(tr('{0} sur {1}',
              [formatBytes(job.bytesDone), formatBytes(job.bytes)]));
          final speed = job.speed;
          if (speed != null && speed > 0) {
            details.add(tr('{0}/s', [formatBytes(speed)]));
          }
          final eta = job.etaSeconds;
          if (eta != null) details.add(tr('{0} restant', [span(eta)]));
          final current = job.current;
          final currentProgress = job.currentProgress;
          if (current != null) {
            note = currentProgress != null && job.files > 1
                ? tr('Copie de {0} ({1} %)',
                    [current, currentProgress.round()])
                : tr('Copie de {0}', [current]);
          }
        }
      case 'import_retrying':
        if (job != null) {
          details.add(tr('essai n° {0}', [job.attempts + 1]));
          final next = job.nextTryAt;
          if (next != null) {
            final at = next.toLocal();
            String two(int n) => n.toString().padLeft(2, '0');
            details.add(tr('à {0}', ['${two(at.hour)}:${two(at.minute)}']));
          }
          note = job.lastError;
        }
      case 'import_unplanned':
        note = tr('Le téléchargement est terminé mais rien ne l’importe.');
      case 'import_failed':
        if (job != null && job.files > 0) {
          details
              .add(tr('{0} sur {1} fichiers copiés', [job.filesDone, job.files]));
        }
        note = transfer.message;
      case 'failed':
      case 'missing':
        note = transfer.message;
    }

    return (label: _label(transfer), details: details, note: note);
  }
}
