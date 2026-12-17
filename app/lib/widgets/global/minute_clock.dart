import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../screens/player/widgets/pause_clock.dart';
import '../../utils/format.dart';

/// L'heure qu'il est, dans le dessin de l'écran de pause ([PauseClock]), qui
/// change d'elle-même à chaque minute. Celle du lecteur et celle de l'en-tête.
///
/// Elle laisse passer le pointeur : dans l'en-tête de Windows et du Mac, ce
/// qui est sous elle déplace la fenêtre.
class MinuteClock extends StatefulWidget {
  const MinuteClock({
    super.key,
    required this.size,
    this.ticking = true,
    this.clock = DateTime.now,
    this.faceKey,
  });

  /// Le corps des chiffres ([PauseClock.size]).
  final double size;

  /// Faux quand l'heure n'est pas à l'image : aucun minuteur ne tourne.
  final bool ticking;

  /// L'heure qu'il est. Injectable : un test n'attend pas la minute suivante.
  final DateTime Function() clock;

  /// La clé du [PauseClock] dessiné, pour qui doit le retrouver.
  final Key? faceKey;

  @override
  State<MinuteClock> createState() => _MinuteClockState();
}

class _MinuteClockState extends State<MinuteClock> {
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(MinuteClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ticking != oldWidget.ticking) _sync();
  }

  /// À la minute suivante, puis de minute en minute : chaque battement se
  /// recale sur l'horloge plutôt que de dériver (comme `PauseInfoOverlay`).
  void _sync() {
    _minute?.cancel();
    _minute = null;
    if (!widget.ticking) return;
    final now = widget.clock();
    final wait = Duration(
      seconds: 60 - now.second,
      milliseconds: -now.millisecond,
    );
    _minute = Timer(wait, () {
      if (!mounted) return;
      setState(() {});
      _sync();
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: PauseClock(
        key: widget.faceKey,
        time: formatEndClock(0, now: widget.clock()),
        size: widget.size,
      ),
    );
  }
}
