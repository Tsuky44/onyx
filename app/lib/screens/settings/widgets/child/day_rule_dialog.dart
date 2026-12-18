import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/child_page.dart';
import '../../../../widgets/global/onyx_dialog.dart';
import '../settings_ui.dart';
import 'screen_time_text.dart';

/// Les durées proposées pour un jour, en minutes. 0 : pas d'écran.
const List<int> _dayMinutes = [0, 15, 30, 45, 60, 90, 120, 150, 180, 240];

/// Les heures de coucher proposées.
const List<String> _bedtimes = [
  '18:30', '19:00', '19:30', '20:00', '20:30', '21:00', //
  '21:30', '22:00', '22:30', '23:00', '23:30', '00:00',
];

/// Demande la durée et l'heure du coucher de [title] (« Lundi », « Tous les
/// jours »). Rend la règle choisie, null pour ne rien changer.
Future<DayRule?> editDayRule(
  BuildContext context, {
  required String title,
  required DayRule current,
}) =>
    showOnyxDialog<DayRule>(
      context: context,
      builder: (_) => _DayRuleDialog(title: title, current: current),
    );

class _DayRuleDialog extends StatefulWidget {
  const _DayRuleDialog({required this.title, required this.current});

  final String title;
  final DayRule current;

  @override
  State<_DayRuleDialog> createState() => _DayRuleDialogState();
}

class _DayRuleDialogState extends State<_DayRuleDialog> {
  late int? _minutes = widget.current.minutes;
  late String _bedtime = widget.current.bedtime;

  /// Les choix, avec celui qui est en place même s'il n'en fait pas partie :
  /// il a pu être réglé par une autre version de l'app.
  static List<T> _with<T>(List<T> options, T? current) => [
        ...options,
        if (current != null && !options.contains(current)) current,
      ];

  @override
  Widget build(BuildContext context) {
    final bedtime = widget.current.bedtime;
    return OnyxDialog(
      title: widget.title,
      width: 520,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsChoiceTile<int?>(
            title: tr('Durée'),
            value: _minutes,
            options: [
              (null, screenMinutesLabel(null)),
              for (final minutes in _with(_dayMinutes, widget.current.minutes))
                (minutes, screenMinutesLabel(minutes)),
            ],
            onChanged: (value) => setState(() => _minutes = value),
          ),
          // Un jour sans écran n'a pas de soirée à arrêter.
          if (_minutes != 0)
            SettingsChoiceTile<String>(
              title: tr('Coucher'),
              subtitle: tr('La lecture s’arrête à cette heure, jusqu’à 6 h.'),
              value: _bedtime,
              options: [
                ('', tr('Aucun')),
                for (final time
                    in _with(_bedtimes, bedtime.isEmpty ? null : bedtime))
                  (time, time),
              ],
              onChanged: (value) => setState(() => _bedtime = value),
            ),
        ],
      ),
      actions: [
        OnyxDialogAction(
          label: tr('Annuler'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        OnyxDialogAction(
          label: tr('Enregistrer'),
          primary: true,
          onPressed: () => Navigator.of(context)
              .pop(DayRule(minutes: _minutes, bedtime: _bedtime)),
        ),
      ],
    );
  }
}
