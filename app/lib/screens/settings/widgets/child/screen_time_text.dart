import '../../../../l10n/locale_formats.dart';
import '../../../../l10n/tr.dart';
import '../../../../models/child_page.dart';
import '../settings_ui.dart' show formatWatchTime;

/// Les mots du temps d'écran, les mêmes chez le parent et dans le lecteur de
/// l'enfant.

/// « 1 h 30 », « Pas d'écran », « Sans limite ».
String screenMinutesLabel(int? minutes) => switch (minutes) {
      null => tr('Sans limite'),
      0 => tr('Pas d’écran'),
      final value => formatWatchTime(value * 60),
    };

/// « 1 h 30 · coucher 20:30 ».
String dayRuleLabel(DayRule rule) => [
      screenMinutesLabel(rule.minutes),
      // Un jour sans écran n'a pas de soirée à arrêter.
      if (rule.bedtime.isNotEmpty && rule.minutes != 0)
        tr('coucher {0}', [rule.bedtime]),
    ].join(' · ');

/// Pourquoi la lecture est arrêtée, pour le parent.
String screenTimeOverLabel(ScreenTimeOver over) => switch (over) {
      ScreenTimeOver.day => tr('Temps du jour écoulé'),
      ScreenTimeOver.week => tr('Temps de la semaine écoulé'),
      ScreenTimeOver.bedtime => tr('L’heure du coucher est passée'),
    };

/// Quand la lecture reprendra ; null quand on ne le sait pas.
String? screenTimeResumeLabel(ScreenTime time, {DateTime? now}) {
  final at = time.resumesAt;
  if (at == null) return null;
  final reference = now ?? DateTime.now();
  // En temps universel : une journée de 23 heures resterait « aujourd'hui ».
  final days = DateTime.utc(at.year, at.month, at.day)
      .difference(DateTime.utc(reference.year, reference.month, reference.day))
      .inDays;
  final clock = LocaleFormats.time(at);
  if (days <= 0) return tr('Reprend à {0}', [clock]);
  if (days == 1) return tr('Reprend demain à {0}', [clock]);
  return tr('Reprend {0} à {1}', [LocaleFormats.weekdayDate(at), clock]);
}
