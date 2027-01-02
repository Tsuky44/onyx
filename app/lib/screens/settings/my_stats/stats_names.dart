import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/locale_formats.dart';
import '../../../l10n/tmdb_genres.dart';
import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../widgets/my_stats/my_stats_insights.dart';
import '../widgets/settings_ui.dart'
    show formatDay, formatShortDate, formatWatchTime;
import 'stats_deck.dart';
import 'stats_tally.dart';

/// Les noms et les couleurs de « Mes stats », les mêmes dans une barre, une
/// infobulle, un filtre et un tableau.

String formatStat(StatsMetric metric, num value) => metric == StatsMetric.time
    ? (value < 1 ? tr('0 min') : formatWatchTime(value.round()))
    : LocaleFormats.integer(value.round());

/// « 12 % », « < 1 % » : une part infime n'est pas rien.
String formatShare(num part, num total) {
  final percent = total == 0 ? 0 : part / total * 100;
  return percent > 0 && percent < 1
      ? tr('< 1 %')
      : tr('{0} %', [percent.round()]);
}

/// « 27 déc. », « 21 au 27 déc. », « décembre 2026 ».
String daysName(StatsDeck deck, Set<int> days) {
  final first = days.reduce(math.min), last = days.reduce(math.max);
  final from = deck.dateOf(first), to = deck.dateOf(last);
  if (first == last) return formatDay(from, capitalize: true);
  if (deck.step == StatsStep.month &&
      deck.binOfDay[first] == deck.binOfDay[last]) {
    return LocaleFormats.monthYear(from);
  }
  return tr('{0} au {1}', [formatShortDate(from), formatShortDate(to)]);
}

String binName(StatsDeck deck, int bin) =>
    daysName(deck, deck.daysOf(bin, bin));

/// « 21 h » ou « 18 h à 24 h ».
String hoursName(Set<int> hours) {
  final first = hours.reduce(math.min), last = hours.reduce(math.max);
  return tr('{0} h à {1} h', [first, last + 1]);
}

String slotName(StatsDeck deck, int slot) => deck.isOthers(slot)
    ? tr('Autres titres')
    : deck.titles[deck.ranked[slot]].title;

String deviceName(StatsDeck deck, int device) {
  final d = deck.devices[device];
  if (d.name.isNotEmpty) return d.name;
  return d.client.isEmpty ? tr('Appareil sans nom') : d.client;
}

String decadeName(int decade) => tr('Années {0}', [decade]);

String genreName(int genre) => tmdbGenreLabel(genre) ?? '';

/// « Nuit », « Matin »… en tête d'une ligne.
String dayPartTitle(DayPart part) => switch (part) {
      DayPart.night => tr('Nuit'),
      DayPart.morning => tr('Matin'),
      DayPart.afternoon => tr('Après-midi'),
      DayPart.evening => tr('Soir'),
    };

/// Le nom de chaque valeur filtrée, pour les puces et les tableaux.
String valueName(StatsDeck deck, StatsAxis axis, int value) => switch (axis) {
      StatsAxis.title => deck.titles[value].title,
      StatsAxis.genre => genreName(value),
      StatsAxis.device => deviceName(deck, value),
      StatsAxis.decade => decadeName(value),
      StatsAxis.weekday => weekdayName(value),
      StatsAxis.day => daysName(deck, {value}),
      StatsAxis.hour => hoursName({value}),
    };

/// La couleur d'un titre dans un graphique.
Color slotColor(StatsDeck deck, int slot) => deck.isOthers(slot)
    ? AppColors.statsOthers
    : slot < AppColors.statsTitles.length
        ? AppColors.statsTitles[slot]
        : AppColors.statsRest;

/// La même teinte, assombrie pour porter du texte.
Color slotTileColor(StatsDeck deck, int slot) => deck.isOthers(slot)
    ? AppColors.statsOthersTile
    : slot < AppColors.statsTiles.length
        ? AppColors.statsTiles[slot]
        : AppColors.statsRestTile;
