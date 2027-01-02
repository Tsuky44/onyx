import 'dart:ui' show Color;

import 'package:dio/dio.dart' show DioException, DioExceptionType, Response;

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/format.dart';
import '../widgets/settings_ui.dart' show formatWatchTime, settingsErrorText;
import 'storage_browser.dart';
import 'storage_bulk_delete.dart';
import 'storage_filters.dart';
import 'storage_presets.dart';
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
      StorageSortKey.added => tr('Ajouté'),
    };

String storageSortTooltip(StorageSortKey key) => switch (key) {
      StorageSortKey.size => tr('Trier par taille'),
      StorageSortKey.lastPlayed => tr('Trier par date de dernière lecture'),
      StorageSortKey.requested => tr('Trier par date de demande'),
      StorageSortKey.added => tr('Trier par date d’ajout'),
    };

/// Le nom d'un tri tout fait.
String storagePresetLabel(StoragePreset preset) => switch (preset) {
      StoragePreset.all => tr('Tout'),
      StoragePreset.never => tr('Jamais regardés'),
      StoragePreset.forgotten =>
        tr('Oubliés depuis {0} mois', [kStorageDefaultMonths]),
      StoragePreset.seen => tr('Vus par qui les a demandés'),
    };

// Ce qu'est un titre, et ce qu'il pèse parmi les siens

/// « 2012 · 2 h 22 », « 5 saisons · 94 épisodes ». Chez un serveur qui ne dit
/// ni l'année ni les saisons, les seuls épisodes, ou rien.
String storageSubtitle(StorageItem item) {
  final year = extractYear(item.releaseDate);
  return [
    if (item.isShow) ...[
      if (item.seasonCount > 0)
        trPlural(item.seasonCount, '{0} saison', '{0} saisons'),
      storageEpisodes(item.episodeCount),
    ] else ...[
      if (year != null) year,
      if (item.durationSeconds > 0) formatWatchTime(item.durationSeconds),
    ],
  ].join(' · ');
}

/// « 3,6 fois un film moyen ». Vide quand il n'y a rien à quoi comparer.
String storageWeightText(int size, StorageKindWeight kind) {
  final average = kind.averageBytes;
  if (kind.count < 2 || average <= 0 || size <= 0) return '';
  final ratio = size / average;
  if (ratio >= 1.15) {
    final times = LocaleFormats.decimal(ratio.toStringAsFixed(1));
    return kind.isShow
        ? tr('{0} fois une série moyenne', [times])
        : tr('{0} fois un film moyen', [times]);
  }
  if (ratio > 0.85) {
    return kind.isShow
        ? tr('le poids d’une série moyenne')
        : tr('le poids d’un film moyen');
  }
  final percent = (ratio * 100).round();
  return kind.isShow
      ? tr('{0} % d’une série moyenne', [percent])
      : tr('{0} % d’un film moyen', [percent]);
}

/// « il restera 9,6 To libres » ; vide chez un serveur qui ne dit pas sa place.
String storageFreeAfterText(StorageBrowser browser) {
  final free = browser.freeAfterSelection;
  return free == null ? '' : tr('il restera {0} libres', [formatBytes(free)]);
}

/// Ce qu'un lecteur d'écran dit d'une ligne, d'un trait, après son titre.
String storageSpokenRow(StorageItem item, {required bool requests}) => [
      formatBytes(item.size),
      if (item.isShow) storageEpisodes(item.episodeCount),
      if (item.isPlaying)
        storagePlayingText(item)
      else
        storageWatchedSentence(item),
      if (requests) storageRequestedSentence(item),
    ].join(', ');

/// Ce que dit la pastille devant « Regardé » : en cours ou récent, oublié,
/// jamais lancé.
Color storageWatchedTone(StorageItem item, {DateTime? now}) {
  if (item.isPlaying) return AppColors.success;
  final last = item.lastPlayedAt;
  if (last == null) return AppColors.warning;
  final limit =
      storageMonthsAgo(kStorageDefaultMonths, now ?? DateTime.now());
  return last.isBefore(limit) ? AppColors.textMuted : AppColors.success;
}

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

/// Le nom du bouton qui supprime [name], avec ce qui l'en empêche.
String storageDeleteLabel(String name, {String? blocked}) {
  final label = tr('Supprimer {0}', [name]);
  return blocked == null ? label : tr('{0} : {1}', [label, blocked]);
}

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

/// Le refus que le serveur a écrit lui-même ({error}) ; nul quand le corps est
/// celui d'un autre : la page d'erreur d'un proxy posé devant lui, en HTML ou
/// en JSON.
Map<Object?, Object?>? _refusalOf(Response<Object?> response) {
  final data = response.data;
  if (data is! Map || data['error'] is! String) return null;
  // Le serveur n'a jamais répondu ces codes : c'est un proxy qui parle.
  final status = response.statusCode ?? 0;
  return status == 408 || status == 504 || status >= 520 ? null : data;
}

/// Les codes par lesquels Cloudflare dit qu'il n'a pas joint le serveur : la
/// requête n'a pas pu y arriver. 520, 522 et 524 n'en sont pas.
const _neverReached = {521, 523, 525, 526, 530};

/// Un proxy a répondu à la place du serveur, qui a pu recevoir la demande et y
/// travaille peut-être encore.
bool _maybeReached(int status) =>
    status == 408 || (status >= 500 && !_neverReached.contains(status));

/// La suppression est partie et on ne sait pas comment elle a fini : pas de
/// réponse (une analyse de bibliothèque fait attendre le serveur), une réponse
/// illisible, celle d'un proxy, ou un serveur qui le dit lui-même (MediaHub ne
/// lui a pas répondu à temps).
bool storageDeleteUncertain(Object error) {
  if (error is TypeError) return true;
  if (error is! DioException) return false;
  final response = error.response;
  if (response != null) {
    final refusal = _refusalOf(response);
    // Un serveur d'avant « uncertain » répondait 502 à tout, y compris à un
    // MediaHub resté muet pendant qu'il effaçait.
    if (refusal != null) {
      return refusal['uncertain'] == true || response.statusCode == 502;
    }
    return _maybeReached(response.statusCode ?? 0);
  }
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
  if (error is DioException) {
    final response = error.response;
    if (response == null) {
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
    final status = response.statusCode ?? 0;
    if (_refusalOf(response) == null) {
      return status == 404
          ? tr('Ce serveur est trop ancien pour cette fonction. Mettez-le à jour.')
          : _proxyError(status);
    }
  }
  return settingsErrorText(error, tr('La suppression a échoué.'));
}

/// Ce qu'on sait d'une réponse qui n'est pas celle du serveur : son code, et si
/// la demande a pu arriver.
String _proxyError(int status) {
  if (_neverReached.contains(status)) {
    return tr('Le proxy devant le serveur n’arrive pas à le joindre (code '
        '{0}) : rien n’a été supprimé.', [status]);
  }
  // Un serveur d'avant ce correctif répond 502 à tout refus, et Cloudflare en
  // remplace l'explication par sa page.
  if (status == 502) {
    return tr('Un proxy a répondu 502 à la place du serveur, et son '
        'explication s’est perdue : la suppression a été refusée, ou se '
        'termine encore. Actualisez dans un instant, et mettez le serveur Onyx '
        'à jour pour lire la raison.');
  }
  if (_maybeReached(status)) {
    return tr('Un proxy a répondu {0} à la place du serveur, sans explication : '
        'la suppression se termine peut-être encore. Actualisez dans un '
        'instant.', [status]);
  }
  return tr('La demande a été refusée sans explication (code {0}), sans doute '
      'par un proxy devant le serveur : rien n’a été supprimé.', [status]);
}
