import 'package:material_ui/material_ui.dart';

import '../../tv/tv_mode.dart';
import '../../utils/app_platform.dart';
import '../../widgets/global/minute_clock.dart';

/// L'heure qu'il est, au bout de l'en-tête : après le compte, avant les
/// boutons de la fenêtre sous Windows. Voir
/// `docs/adr/2026-12-17-tsuky-l-heure-dans-l-en-tete.md`.
class ShellHeaderClock extends StatelessWidget {
  const ShellHeaderClock({super.key, this.clock = DateTime.now});

  final DateTime Function() clock;

  /// Sous cette largeur, une fenêtre garde sa place pour les onglets.
  static const double minWindowWidth = 1050;

  static const double _size = 19;

  /// Lue depuis le canapé.
  static const double _tvSize = 22;

  /// Vrai là où rien d'autre ne donne déjà l'heure : un téléviseur, un
  /// ordinateur, le web. Une tablette a sa barre d'état juste au-dessus.
  static bool showsFor(BuildContext context) {
    if (TvScope.of(context)) return true;
    if (!AppPlatform.isDesktop && !AppPlatform.isWeb) return false;
    return MediaQuery.sizeOf(context).width >= minWindowWidth;
  }

  @override
  Widget build(BuildContext context) {
    if (!showsFor(context)) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const HeaderDivider(left: 14, right: 14),
        MinuteClock(
          size: TvScope.of(context) ? _tvSize : _size,
          // Une page posée par-dessus la coquille (le lecteur) l'arrête.
          ticking: TickerMode.valuesOf(context).enabled,
          clock: clock,
        ),
      ],
    );
  }
}

/// Le trait qui sépare deux groupes au bout de l'en-tête.
class HeaderDivider extends StatelessWidget {
  const HeaderDivider({super.key, required this.left, required this.right});

  final double left;
  final double right;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 20,
      margin: EdgeInsets.only(left: left, right: right),
      color: Colors.white.withValues(alpha: 0.16),
    );
  }
}
