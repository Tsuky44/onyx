import 'package:dio/dio.dart' show DioException, DioExceptionType;

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../utils/format.dart';
import '../widgets/settings_ui.dart' show formatWatchTime, settingsErrorText;
import 'storage_bulk_delete.dart';
import 'storage_filters.dart';
import 'storage_query.dart';

/// Tout ce que le gestionnaire de stockage écrit. Les libellés des filtres et
/// leurs explications sont ceux de MediaHub.

// Les dates

/// « à l'instant », « il y a 3 h », « hier », « il y a 2 mois » : la date
/// relative de MediaHub (`formatLastPlayed`).
String storageAgo(DateTime moment, {DateTime? now}) {
  final elapsed = (now ?? DateTime.now()).difference(moment);
  if (elapsed.inSeconds < 60) return tr('à l’instant');
  if (elapsed.inMinutes < 60) return tr('il y a {0} min', [elapsed.inMinutes]);
  if (elapsed.inHours < 24) return tr('il y a {0} h', [elapsed.inHours]);
  final days = elapsed.inDays;
  if (days == 1) return tr('hier');
  if (days < 30) return tr('il y a {0} jours', [days]);
  final months = days ~/ 30;
  if (months < 12) return tr('il y a {0} mois', [months]);
  // De 360 à 364 jours, MediaHub écrit « il y a 0 an ».
  final years = days < 365 ? 1 : days ~/ 365;
  return years == 1 ? tr('il y a 1 an') : tr('il y a {0} ans', [years]);
}

/// « 20 octobre 2026 à 23:47 » : la date exacte, en infobulle.
String storageExactDate(DateTime moment) => tr('{0} à {1}',
    [LocaleFormats.longDate(moment), LocaleFormats.time(moment)]);

/// La case « Regardé » d'une ligne.
String storageWatchedText(StorageItem item, {DateTime? now}) {
  final last = item.lastPlayedAt;
  return last == null ? tr('Jamais') : storageAgo(last, now: now);
}

/// La case « Demandé » d'une ligne.
String storageRequestedText(StorageItem item, {DateTime? now}) {
  final date = item.requestedAt;
  return date == null ? '—' : storageAgo(date, now: now);
}

/// « Regardé il y a 3 mois », « Jamais regardé » : la même chose hors d'un
/// tableau, où aucune colonne ne dit de quelle date il s'agit.
String storageWatchedSentence(StorageItem item, {DateTime? now}) {
  final last = item.lastPlayedAt;
  return last == null
      ? tr('Jamais regardé')
      : tr('Regardé {0}', [storageAgo(last, now: now)]);
}

/// « Demandé hier par max », « Jamais demandé ».
String storageRequestedSentence(StorageItem item, {DateTime? now}) {
  final date = item.requestedAt;
  final who = item.requesters.join(', ');
  if (date == null) {
    return who.isEmpty
        ? tr('Jamais demandé')
        : tr('Demandé par {0}', [who]);
  }
  final when = storageAgo(date, now: now);
  return who.isEmpty
      ? tr('Demandé {0}', [when])
      : tr('Demandé {0} par {1}', [when, who]);
}

/// « 24 épisodes ».
String storageEpisodes(int count) =>
    trPlural(count, '{0} épisode', '{0} épisodes');

// La lecture en cours

/// « Léa regarde ce contenu en ce moment ». Vide pour un titre que personne
/// ne regarde.
String storagePlayingText(StorageItem item) {
  if (!item.isPlaying) return '';
  return trPlural(
    item.playingBy.length,
    '{1} regarde ce contenu en ce moment',
    '{1} regardent ce contenu en ce moment',
    [item.playingBy.join(', ')],
  );
}

// Les filtres

String storageDateModeLabel(StorageDateMode mode, {bool requested = false}) =>
    switch (mode) {
      StorageDateMode.any => tr('Peu importe'),
      StorageDateMode.never => requested ? tr('Jamais demandé') : tr('Jamais'),
      StorageDateMode.olderOrNever => tr('Jamais ou il y a plus de'),
      StorageDateMode.olderThan => tr('Il y a plus de'),
      StorageDateMode.within => tr('Dans les derniers'),
    };

String storageWatchedHint(StorageDateMode mode, int months) => switch (mode) {
      StorageDateMode.any => tr('Aucun filtre'),
      StorageDateMode.never => tr('Jamais lu par aucun utilisateur'),
      StorageDateMode.olderOrNever =>
        tr('Jamais regardé, ou pas depuis {0} mois', [months]),
      StorageDateMode.olderThan =>
        tr('Regardé, mais pas depuis {0} mois', [months]),
      StorageDateMode.within =>
        tr('Regardé au cours des {0} derniers mois', [months]),
    };

String storageRequestedHint(StorageDateMode mode, int months) =>
    switch (mode) {
      StorageDateMode.any => tr('Aucun filtre'),
      StorageDateMode.never => tr('Présent sans aucune demande'),
      StorageDateMode.olderOrNever =>
        tr('Jamais demandé, ou demandé il y a plus de {0} mois', [months]),
      StorageDateMode.olderThan =>
        tr('Demandé il y a plus de {0} mois', [months]),
      StorageDateMode.within =>
        tr('Demandé au cours des {0} derniers mois', [months]),
    };

/// « Ajouté » n'a ni « jamais » ni « jamais ou il y a plus de » : un titre du
/// disque a toujours été ajouté.
String storageAddedHint(StorageDateMode mode, int months) => switch (mode) {
      StorageDateMode.any => tr('Aucun filtre'),
      StorageDateMode.olderThan ||
      StorageDateMode.olderOrNever =>
        tr('Ajouté au serveur il y a plus de {0} mois', [months]),
      StorageDateMode.within ||
      StorageDateMode.never =>
        tr('Ajouté au cours des {0} derniers mois', [months]),
    };

String storageMinSizeLabel(int gb) =>
    gb == 0 ? tr('Toutes') : tr('{0} Go et plus', [gb]);

/// Ce qu'une puce allumée dit de son filtre : « jamais ou > 6 mois ».
String storageDateFilterSummary(StorageDateFilter filter) =>
    switch (filter.mode) {
      StorageDateMode.any => tr('peu importe'),
      StorageDateMode.never => tr('jamais'),
      StorageDateMode.olderOrNever =>
        tr('jamais ou > {0} mois', [filter.months]),
      StorageDateMode.olderThan => tr('> {0} mois', [filter.months]),
      StorageDateMode.within => tr('< {0} mois', [filter.months]),
    };

// Le tri

String storageSortLabel(StorageSortKey key) => switch (key) {
      StorageSortKey.size => tr('Taille'),
      StorageSortKey.lastPlayed => tr('Regardé'),
      StorageSortKey.requested => tr('Demandé'),
    };

String storageSortTooltip(StorageSortKey key) => switch (key) {
      StorageSortKey.size => tr('Trier par taille'),
      StorageSortKey.lastPlayed => tr('Trier par date de dernière lecture'),
      StorageSortKey.requested => tr('Trier par date de demande'),
    };

// Le détail

/// Une saison telle qu'on la nomme : son titre, sinon son numéro.
String storageSeasonName(StorageSeason season) {
  if (season.title.isNotEmpty) return season.title;
  return season.number == 0
      ? tr('Épisodes spéciaux')
      : tr('Saison {0}', [season.number]);
}

/// « S2 · E4 à 12 min sur 50 min · 7/20 épisodes vus », ou pour un film
/// « 35 min sur 2 h 10 (27 %) ».
String storageViewerText(StorageViewer viewer, {required bool show}) {
  String at(int position, int duration) => duration > 0
      ? tr('{0} sur {1}',
          [formatWatchTime(position), formatWatchTime(duration)])
      : formatWatchTime(position);
  if (!show) {
    if (viewer.finished) return tr('Film terminé');
    final pct = viewer.durationSeconds > 0
        ? (viewer.positionSeconds * 100 / viewer.durationSeconds).round()
        : 0;
    return tr('{0} ({1} %)',
        [at(viewer.positionSeconds, viewer.durationSeconds), pct]);
  }
  final watched = tr('{0}/{1} épisodes vus',
      [viewer.watchedEpisodes, viewer.totalEpisodes]);
  if (viewer.finished) return tr('Série terminée · {0}', [watched]);
  final current = viewer.currentEpisode;
  if (current == null) return watched;
  final where = current.finished
      ? tr('S{0} · E{1} fini', [current.season, current.episode])
      : tr('S{0} · E{1} à {2}', [
          current.season,
          current.episode,
          at(current.positionSeconds, current.durationSeconds),
        ]);
  return '$where · $watched';
}

String storageRequestStatus(String status) => switch (status) {
      'pending' => tr('En attente'),
      'approved' => tr('Approuvée'),
      'processing' => tr('En téléchargement'),
      'partial' => tr('En partie disponible'),
      'available' => tr('Disponible'),
      'declined' => tr('Refusée'),
      _ => status,
    };

// La suppression

/// « 12,4 Go libérés · retiré de sorraa · 2 demande(s) supprimée(s) ».
String storageDeletedText(StorageDeleteReport report) {
  final parts = [tr('{0} libérés', [formatBytes(report.bytesFreed)])];
  final hub = report.mediaHub;
  if (hub != null) {
    if (hub.managerRemoved) {
      parts.add(hub.manager == 'sorraa'
          ? tr('retiré de sorraa')
          : tr('retiré de Radarr/Sonarr'));
    }
    if (hub.requestsRemoved > 0) {
      parts.add(tr('{0} demande(s) supprimée(s)', [hub.requestsRemoved]));
    }
  }
  return '${parts.join(' · ')}.';
}

/// La suppression est partie et on ne sait pas comment elle a fini : pas de
/// réponse (une analyse de bibliothèque fait attendre le serveur), ou une
/// réponse illisible.
bool storageDeleteUncertain(Object error) {
  if (error is TypeError) return true;
  if (error is! DioException || error.response != null) return false;
  return switch (error.type) {
    DioExceptionType.receiveTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.connectionError ||
    DioExceptionType.unknown =>
      true,
    _ => false,
  };
}

/// Pourquoi une suppression a échoué : le message du serveur quand il en
/// donne un, sinon ce que l'app en sait.
String storageDeleteError(Object error) {
  if (error is StorageServerChanged) {
    return tr('Le serveur actif a changé : rien n’a été supprimé.');
  }
  if (error is TypeError) {
    return tr('La réponse du serveur est illisible : le titre est peut-être '
        'déjà supprimé. Actualisez dans un instant.');
  }
  if (error is DioException && error.response == null) {
    return switch (error.type) {
      // Le serveur travaille peut-être encore : dire « échec » tout court
      // ferait croire que le titre est intact.
      DioExceptionType.receiveTimeout ||
      DioExceptionType.sendTimeout =>
        tr('Le serveur met trop de temps à répondre : la suppression se '
            'termine peut-être encore. Actualisez dans un instant.'),
      DioExceptionType.connectionError ||
      DioExceptionType.unknown =>
        tr('La connexion au serveur s’est coupée : la suppression se termine '
            'peut-être encore. Actualisez dans un instant.'),
      _ => tr('Le serveur ne répond pas.'),
    };
  }
  return settingsErrorText(error, tr('La suppression a échoué.'));
}
