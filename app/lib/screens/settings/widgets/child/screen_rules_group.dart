import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/child_page.dart';
import '../../../../theme/app_icons.dart';
import '../my_stats/my_stats_insights.dart' show weekdayName;
import '../settings_pick_dialog.dart';
import '../settings_ui.dart';
import 'day_rule_dialog.dart';
import 'screen_time_text.dart';

/// Les durées proposées pour une semaine, en minutes.
const List<int> _weekMinutes = [120, 180, 300, 420, 600, 840, 1200];

/// Les limites de l'enfant : par jour, par semaine, et l'heure du coucher.
///
/// « Tous les jours » suffit à la plupart des familles : les sept jours ne se
/// déroulent qu'à la demande, ou quand ils diffèrent déjà.
class ScreenRulesGroup extends StatefulWidget {
  const ScreenRulesGroup({
    super.key,
    required this.rules,
    required this.onChanged,
  });

  final ScreenRules rules;

  /// Null pendant un envoi.
  final ValueChanged<ScreenRules>? onChanged;

  @override
  State<ScreenRulesGroup> createState() => _ScreenRulesGroupState();
}

class _ScreenRulesGroupState extends State<ScreenRulesGroup> {
  bool _expanded = false;

  ScreenRules get _rules => widget.rules;

  Future<void> _editDays(String title, List<int> days) async {
    final current = _rules.days[days.first];
    final rule = await editDayRule(context, title: title, current: current);
    if (rule == null || !mounted) return;
    _send(_rules.withDays(days, rule));
  }

  Future<void> _editWeek() async {
    final current = _rules.weekMinutes;
    // Un record, parce que « Sans limite » vaut null et qu'un dialogue annulé
    // rend null aussi.
    final choice = await pickSettingsOption<({int? minutes})>(
      context,
      title: tr('Par semaine'),
      message: tr('Du lundi au dimanche, en plus de la limite de chaque jour.'),
      current: (minutes: current),
      options: [
        ((minutes: null), screenMinutesLabel(null)),
        for (final minutes in _weekMinutes)
          ((minutes: minutes), screenMinutesLabel(minutes)),
        if (current != null && !_weekMinutes.contains(current))
          ((minutes: current), screenMinutesLabel(current)),
      ],
    );
    if (choice == null || !mounted) return;
    _send(_rules.withWeek(choice.minutes));
  }

  void _send(ScreenRules rules) {
    if (rules != _rules) widget.onChanged?.call(rules);
  }

  @override
  Widget build(BuildContext context) {
    final same = _rules.sameEveryDay;
    final enabled = widget.onChanged != null;
    final everyDay = tr('Tous les jours');
    return SettingsGroup(
      icon: AppIcons.schedule,
      title: tr('Limites'),
      subtitle: tr('La première atteinte arrête la lecture'),
      footer: tr('Une journée commence à 6 h. Un message prévient cinq minutes '
          'avant la fin.'),
      children: [
        SettingsTile(
          title: everyDay,
          subtitle:
              same ? dayRuleLabel(_rules.days.first) : tr('Selon le jour'),
          onTap: enabled
              ? () => _editDays(everyDay, const [0, 1, 2, 3, 4, 5, 6])
              : null,
        ),
        if (same && !_expanded)
          SettingsTile(
            title: tr('Régler jour par jour'),
            showChevron: false,
            trailing: const Icon(Icons.expand_more_rounded, size: 20),
            compactTrailing: true,
            onTap: () => setState(() => _expanded = true),
          )
        else
          for (final (index, rule) in _rules.days.indexed)
            SettingsTile(
              title: weekdayName(index),
              subtitle: dayRuleLabel(rule),
              onTap:
                  enabled ? () => _editDays(weekdayName(index), [index]) : null,
            ),
        SettingsTile(
          title: tr('Par semaine'),
          subtitle: screenMinutesLabel(_rules.weekMinutes),
          onTap: enabled ? _editWeek : null,
        ),
      ],
    );
  }
}
