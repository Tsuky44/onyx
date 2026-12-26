import 'package:flutter/foundation.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tr.dart';
import '../../../models/server_notice.dart';
import '../../../services/notices/notice.dart';

/// Une ligne de la cloche : gardée par le serveur ([notice]), ou dite par
/// l'app sur cet appareil seulement ([entry] : la télé pilotée ne répond
/// plus).
@immutable
class BellLine {
  const BellLine.server(ServerNotice this.notice) : entry = null;
  const BellLine.local(NoticeEntry this.entry) : notice = null;

  final ServerNotice? notice;
  final NoticeEntry? entry;

  String get id => notice == null ? entry!.id : 'server-${notice!.id}';
  String get title => notice?.title ?? entry!.message;
  String get body => notice?.body ?? entry!.detail ?? '';
  DateTime get at => notice?.at ?? entry!.at;
  bool get read => notice?.read ?? entry!.read;

  /// Ce que la ligne dépliée montre de plus.
  bool get hasDetails {
    final notice = this.notice;
    return notice != null &&
        (notice.steps.isNotEmpty ||
            notice.facts.isNotEmpty ||
            notice.progress != null ||
            notice.actions.isNotEmpty);
  }

  /// La toucher mène quelque part.
  bool get opens => notice?.route.isNotEmpty ?? entry!.onOpen != null;

  /// Les deux cloches en une, la plus récente d'abord.
  static List<BellLine> merge(
          List<ServerNotice> notices, List<NoticeEntry> entries) =>
      [
        for (final notice in notices) BellLine.server(notice),
        for (final entry in entries) BellLine.local(entry),
      ]..sort((a, b) => b.at.compareTo(a.at));
}

/// Les filtres de la cloche.
enum BellFilter {
  all,
  requests,
  series,
  rest,
  server;

  String get label => switch (this) {
        BellFilter.all => tr('Toutes'),
        BellFilter.requests => tr('Demandes'),
        BellFilter.series => tr('Séries'),
        BellFilter.rest => tr('Le reste'),
        BellFilter.server => tr('Serveur'),
      };

  bool keeps(BellLine line) => this == all || this == _of(line);

  static BellFilter _of(BellLine line) => switch (line.notice?.category) {
        'requests' => requests,
        'series' => series,
        'admin' => server,
        _ => rest,
      };

  /// Ceux qui valent pour ces lignes ; un seul genre ne se filtre pas.
  static List<BellFilter> forLines(List<BellLine> lines) {
    final present = {for (final line in lines) _of(line)};
    if (present.length < 2) return const [];
    return [
      for (final filter in values)
        if (filter == all || present.contains(filter)) filter,
    ];
  }
}

/// « Aujourd'hui », « Hier », « lundi 14 septembre ».
String bellDay(DateTime at, DateTime now) {
  final days = DateTime.utc(now.year, now.month, now.day)
      .difference(DateTime.utc(at.year, at.month, at.day))
      .inDays;
  if (days <= 0) return tr('Aujourd’hui');
  if (days == 1) return tr('Hier');
  final label = LocaleFormats.weekdayDate(at);
  return label[0].toUpperCase() + label.substring(1);
}

/// « À l'instant », « Il y a 5 min », puis l'heure une fois le jour passé.
String bellAge(DateTime at, DateTime now) {
  if (bellDay(at, now) != bellDay(now, now)) return LocaleFormats.time(at);
  final elapsed = now.difference(at);
  if (elapsed.inMinutes < 1) return tr('À l’instant');
  if (elapsed.inHours < 1) return tr('Il y a {0} min', [elapsed.inMinutes]);
  return tr('Il y a {0} h', [elapsed.inHours]);
}
