import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../utils/format.dart';
import '../pause_clock.dart';
import 'onyx_chrome_theme.dart';

/// L'heure qu'il est, au milieu de la barre du haut d'un téléviseur et d'un
/// écran à souris. Voir
/// `docs/adr/2026-12-16-tsuky-l-heure-au-centre-du-lecteur.md`.
///
/// Le dessin de l'écran de pause ([PauseClock]) : les heures en blanc, les
/// minutes en gris, sans deux-points. Une seule heure dans tout le lecteur,
/// à une autre taille.
class OnyxChromeClock extends StatefulWidget {
  const OnyxChromeClock({
    super.key,
    required this.metrics,
    required this.ticking,
    this.clock = DateTime.now,
  });

  final OnyxChromeMetrics metrics;

  /// Le chrome est à l'image. Masqué, il ne réveille rien de tout le film.
  final bool ticking;

  /// L'heure qu'il est. Injectable : un test n'attend pas la minute suivante.
  final DateTime Function() clock;

  /// Le corps des chiffres : un peu au-dessus de la ligne de ce qu'on regarde
  /// ([OnyxChromeMetrics.metaSize]), bien en dessous du logo. L'utilisateur la
  /// voulait discrète : « je veux pas que ce soit trop gros ».
  static double sizeFor(OnyxChromeMetrics m) => m.metaSize * 1.3;

  @override
  State<OnyxChromeClock> createState() => _OnyxChromeClockState();
}

class _OnyxChromeClockState extends State<OnyxChromeClock> {
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(OnyxChromeClock oldWidget) {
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
        key: const ValueKey('onyx-clock'),
        time: formatEndClock(0, now: widget.clock()),
        size: OnyxChromeClock.sizeFor(widget.metrics),
      ),
    );
  }
}
