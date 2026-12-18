import 'dart:async';

import 'package:dio/dio.dart' show DioException;
import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/child_page.dart';
import '../../../widgets/global/onyx_dialog.dart';
import '../../settings/widgets/child/screen_time_text.dart';

/// Le temps d'écran d'un profil enfant pendant la lecture (ADR
/// 2026-12-18-fytroz-la-page-de-l-enfant).
///
/// Le serveur coupe de toute façon le flux : sans cette veille, l'enfant
/// verrait une panne. Elle prévient cinq minutes avant la fin, puis rend la
/// main à l'écran, qui s'en va en disant pourquoi.
///
/// Une question sans réponse n'arrête rien : un film téléchargé se regarde
/// sans réseau.
class ScreenTimeWatch {
  ScreenTimeWatch({
    required this.read,
    required this.isLeaving,
    required this.onEndingSoon,
    required this.onOver,
  });

  /// Demande au serveur où en est l'enfant.
  final Future<ScreenTime> Function() read;

  /// Le lecteur s'en va, ou n'est plus monté.
  final bool Function() isLeaving;

  /// Il reste ce nombre de minutes, dit une seule fois.
  final ValueChanged<int> onEndingSoon;

  /// La lecture doit s'arrêter. Appelé une seule fois : la veille s'arrête là.
  final ValueChanged<ScreenTime> onOver;

  /// Un parent peut changer les règles ou accorder du temps pendant le film.
  static const Duration _interval = Duration(seconds: 30);

  /// Le serveur arrondit : sans plancher, les dernières secondes le
  /// questionneraient en boucle.
  static const Duration _shortest = Duration(seconds: 5);
  static const Duration _soon = Duration(minutes: 5);

  Timer? _timer;
  bool _warned = false;
  bool _disposed = false;

  void start() => unawaited(_check());

  Future<void> _check() async {
    _timer?.cancel();
    if (_disposed || isLeaving()) return;
    ScreenTime? time;
    try {
      time = await read();
    } catch (e) {
      // Un serveur d'avant le temps d'écran n'en aura pas davantage dans
      // trente secondes.
      if (e is DioException && e.response?.statusCode == 404) return;
      debugPrint('ScreenTimeWatch: $e');
    }
    if (_disposed || isLeaving()) return;
    if (time != null && time.over != null) {
      onOver(time);
      return;
    }
    final remaining = time?.remaining;
    if (time != null) _warnIfSoon(remaining);
    _timer = Timer(_nextCheck(remaining), () => unawaited(_check()));
  }

  void _warnIfSoon(Duration? remaining) {
    if (remaining == null || remaining > _soon) {
      // Un parent a accordé du temps : la prochaine fin se dira aussi.
      _warned = false;
      return;
    }
    if (_warned) return;
    _warned = true;
    onEndingSoon((remaining.inSeconds + 59) ~/ 60);
  }

  /// La fin prévue, si elle tombe avant la prochaine question.
  static Duration _nextCheck(Duration? remaining) {
    if (remaining == null || remaining >= _interval) return _interval;
    final end = remaining + const Duration(seconds: 1);
    return end < _shortest ? _shortest : end;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}

/// Dit à l'enfant pourquoi son film s'est arrêté, et quand il reprendra.
Future<void> showScreenTimeOver(BuildContext context, ScreenTime time) =>
    showOnyxDialog<void>(
      context: context,
      builder: (ctx) => OnyxDialog(
        title: switch (time.over) {
          ScreenTimeOver.week => tr('C’est fini pour cette semaine'),
          ScreenTimeOver.bedtime => tr('C’est l’heure du coucher'),
          ScreenTimeOver.day || null => tr('C’est fini pour aujourd’hui'),
        },
        message: [
          if (screenTimeResumeLabel(time) case final resume?) '$resume.',
          tr('Un parent peut accorder du temps en plus.'),
        ].join(' '),
        actions: [
          OnyxDialogAction(
            label: tr('D’accord'),
            primary: true,
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
