/// L'historique des lectures, tel que `server/handlers/playback_history.go` le
/// rend, et ce qu'on lui demande de garder.
library;

import '../l10n/tr.dart';
import '../utils/watched_verdict.dart';
import 'server_activity.dart' show PlayMethod;

DateTime _date(Object? raw) =>
    DateTime.tryParse(raw as String? ?? '')?.toLocal() ??
    DateTime.fromMillisecondsSinceEpoch(0);

int _int(Object? raw) => (raw as num?)?.toInt() ?? 0;

String _str(Object? raw) => raw as String? ?? '';

/// Comment une lecture a fini.
enum PlayOutcome { running, failed, finished, stopped }

class PlaybackHistoryEntry {
  final int id;
  final int userId;
  final String username;
  final int mediaId;

  /// La série d'un épisode ; 0 quand elle n'est plus dans la bibliothèque, ou
  /// quand le serveur ne la dit pas encore.
  final int showId;
  final String mediaType;
  final String title;
  final String subtitle;
  final String showTitle;
  final String posterUrl;

  /// La vignette de l'épisode, vide quand il n'en a pas à lui.
  final String stillUrl;
  final String deviceName;
  final String client;
  final PlayMethod playMethod;
  final DateTime startedAt;
  final DateTime endedAt;
  final int watchedSeconds;
  final int positionSeconds;
  final int durationSeconds;

  /// L'appareil lit encore : [endedAt] n'est que son dernier signal.
  final bool active;

  /// Le lecteur a écrit au moins une erreur.
  final bool hasError;

  /// Le nombre de coupures. Null quand rien n'a été mesuré, ce qui n'est pas
  /// « aucune coupure ».
  final int? bufferingEvents;

  const PlaybackHistoryEntry({
    required this.id,
    required this.userId,
    required this.username,
    required this.mediaId,
    required this.mediaType,
    required this.title,
    required this.subtitle,
    required this.showTitle,
    required this.posterUrl,
    required this.deviceName,
    required this.client,
    required this.playMethod,
    required this.startedAt,
    required this.endedAt,
    required this.watchedSeconds,
    required this.positionSeconds,
    required this.durationSeconds,
    this.showId = 0,
    this.stillUrl = '',
    this.active = false,
    this.hasError = false,
    this.bufferingEvents,
  });

  bool get isEpisode => showTitle.isNotEmpty;

  String get headline => isEpisode ? showTitle : title;

  String get detail => !isEpisode
      ? ''
      : [if (subtitle.isNotEmpty) subtitle, title].join(' · ');

  /// Le titre à ouvrir : la série d'un épisode, le film lui-même. 0 quand il
  /// n'y a plus rien à ouvrir.
  int get titleId => isEpisode ? showId : mediaId;

  /// La saison d'un épisode, lue dans « S03E36 ».
  int? get season {
    final match = RegExp(r'^S(\d+)E').firstMatch(subtitle);
    return match == null ? null : int.parse(match.group(1)!);
  }

  /// La part du média atteinte, entre 0 et 1. Null sans durée connue.
  double? get progress => durationSeconds <= 0
      ? null
      : (positionSeconds / durationSeconds).clamp(0.0, 1.0);

  /// Une lecture en erreur sous ce seuil n'a rien montré : le serveur ne la
  /// garde que pour son journal (`playbackMinSeconds`).
  static const int _minWatchedSeconds = 30;

  PlayOutcome get outcome {
    if (active) return PlayOutcome.running;
    if (hasError && watchedSeconds < _minWatchedSeconds) {
      return PlayOutcome.failed;
    }
    return countsAsWatched(
            positionSeconds: positionSeconds, durationSeconds: durationSeconds)
        ? PlayOutcome.finished
        : PlayOutcome.stopped;
  }

  /// Une erreur ou une coupure : ce que garde le filtre « À problème ».
  bool get hasIssue => hasError || (bufferingEvents ?? 0) > 0;

  factory PlaybackHistoryEntry.fromJson(Map<String, dynamic> json) =>
      PlaybackHistoryEntry(
        id: _int(json['id']),
        userId: _int(json['user_id']),
        username: _str(json['username']),
        mediaId: _int(json['media_id']),
        showId: _int(json['show_id']),
        mediaType: _str(json['media_type']),
        title: _str(json['title']),
        subtitle: _str(json['subtitle']),
        showTitle: _str(json['show_title']),
        posterUrl: _str(json['poster_url']),
        stillUrl: _str(json['still_url']),
        deviceName: _str(json['device_name']),
        client: _str(json['client']),
        playMethod: PlayMethod.parse(json['play_method'] as String?),
        startedAt: _date(json['started_at']),
        endedAt: _date(json['ended_at']),
        watchedSeconds: _int(json['watched_seconds']),
        positionSeconds: _int(json['position_seconds']),
        durationSeconds: _int(json['duration_seconds']),
        active: json['active'] as bool? ?? false,
        hasError: json['has_error'] as bool? ?? false,
        bufferingEvents: (json['buffering_events'] as num?)?.toInt(),
      );
}

/// Depuis quand on regarde l'historique.
enum HistoryPeriod {
  today(1, 'Aujourd’hui'),
  week(7, '7 derniers jours'),
  month(30, '30 derniers jours'),
  all(0, 'Tout l’historique');

  const HistoryPeriod(this._days, this._label);

  final int _days;
  final String _label;

  String get label => tr(_label);

  /// Le début du premier jour, à l'heure de l'appareil ; aujourd'hui compte
  /// pour un. Null : depuis toujours.
  DateTime? since(DateTime now) => this == all
      ? null
      : DateTime(now.year, now.month, now.day - (_days - 1));
}

/// Ce qu'on garde de l'historique.
class HistoryFilter {
  const HistoryFilter({
    this.userId,
    this.period = HistoryPeriod.week,
    this.device,
    this.method,
    this.query = '',
    this.issues = false,
  });

  final int? userId;
  final HistoryPeriod period;
  final String? device;
  final PlayMethod? method;
  final String query;

  /// Seulement les lectures en erreur ou coupées.
  final bool issues;

  /// Un filtre retire des lectures en plus de la période.
  bool get narrows =>
      userId != null ||
      device != null ||
      method != null ||
      query.trim().isNotEmpty ||
      issues;

  /// [userId], [device] et [method] passent par une fonction, pour qu'on
  /// puisse les remettre à null.
  HistoryFilter copyWith({
    int? Function()? userId,
    HistoryPeriod? period,
    String? Function()? device,
    PlayMethod? Function()? method,
    String? query,
    bool? issues,
  }) =>
      HistoryFilter(
        userId: userId == null ? this.userId : userId(),
        period: period ?? this.period,
        device: device == null ? this.device : device(),
        method: method == null ? this.method : method(),
        query: query ?? this.query,
        issues: issues ?? this.issues,
      );

  /// Les paramètres de `GET /api/admin/history`.
  Map<String, dynamic> toQuery({DateTime? now}) {
    final since = period.since(now ?? DateTime.now());
    return {
      if (userId != null) 'user_id': userId,
      if (since != null) 'since': since.toUtc().toIso8601String(),
      if (device != null) 'device': device,
      if (method != null) 'method': method!.wire,
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (issues) 'issues': 1,
    };
  }
}

/// Ce que la barre de filtres propose, sous les filtres déjà posés.
class HistoryFacets {
  const HistoryFacets({this.devices = const [], this.issues = 0});

  /// Le plus utilisé d'abord.
  final List<String> devices;
  final int issues;

  factory HistoryFacets.fromJson(Map<String, dynamic> json) => HistoryFacets(
        devices: ((json['devices'] as List?) ?? const []).cast<String>(),
        issues: _int(json['issues']),
      );
}

/// Ce que le serveur sait d'un titre, tous comptes confondus : la série
/// entière pour un épisode.
class HistoryTitleStats {
  const HistoryTitleStats({
    required this.users,
    required this.plays,
    required this.watchedSeconds,
  });

  final int users;
  final int plays;
  final int watchedSeconds;

  factory HistoryTitleStats.fromJson(Map<String, dynamic> json) =>
      HistoryTitleStats(
        users: _int(json['users']),
        plays: _int(json['plays']),
        watchedSeconds: _int(json['watched_seconds']),
      );
}
