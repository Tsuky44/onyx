import 'package:material_ui/material_ui.dart';

import '../../../../widgets/global/minute_clock.dart';
import 'onyx_chrome_theme.dart';

/// L'heure qu'il est, au milieu de la barre du haut d'un téléviseur et d'un
/// écran à souris. Voir
/// `docs/adr/2026-12-16-tsuky-l-heure-au-centre-du-lecteur.md`.
///
/// Le dessin de l'écran de pause (`PauseClock`), à une autre taille : une seule
/// heure dans tout le lecteur.
class OnyxChromeClock extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return MinuteClock(
      faceKey: const ValueKey('onyx-clock'),
      size: sizeFor(metrics),
      ticking: ticking,
      clock: clock,
    );
  }
}
