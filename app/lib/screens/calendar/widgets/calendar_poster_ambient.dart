import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../../widgets/global/glass_chrome.dart';

/// Fond d'ambiance tiré de l'affiche 2:3 quand un titre n'a pas d'image 16:9
/// (`backdropUrl == null`) : l'affiche étirée sur tout le cadre, floutée et
/// assombrie, derrière l'affiche nette.
///
/// Le dégradé de teinte qui servait de fond n'avait aucun rapport avec
/// l'œuvre (un vert derrière une affiche orange) et faisait d'une rangée de
/// vignettes un patchwork. Le flou suit la règle du verre ([glassBlurs]) :
/// coupé sur le web et en mode léger, où un voile plus dense le remplace.
/// Un décodage minuscule seul ne suffisait pas : TMDB ne sert rien sous
/// 92 px, et agrandie, l'affiche restait lisible (visages, lettrage).
class CalendarPosterAmbient extends StatelessWidget {
  const CalendarPosterAmbient({
    super.key,
    required this.url,
    this.sigma = 18,
    this.veil = 0.5,
  });

  /// URL déjà résolue de l'affiche.
  final String url;

  /// Rayon du flou, à régler sur la taille du cadre.
  final double sigma;

  /// Opacité du voile charbon posé sur l'image floutée.
  final double veil;

  /// Floutée à ce point, une petite image suffit : la décoder à la taille du
  /// cadre coûterait sans rien voir.
  static const double _decodeWidth = 92;

  @override
  Widget build(BuildContext context) {
    final blurs = glassBlurs(context);
    final image = AppNetworkImage(
      url: url,
      fit: BoxFit.cover,
      decodeWidth: _decodeWidth,
      placeholder: const SizedBox.shrink(),
      errorWidget: const SizedBox.shrink(),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (blurs)
          ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: sigma,
                sigmaY: sigma,
                tileMode: TileMode.clamp,
              ),
              child: image,
            ),
          )
        else
          image,
        ColoredBox(
          color: AppColors.background.withValues(
            alpha: blurs ? veil : (veil + 0.3).clamp(0.0, 0.9),
          ),
        ),
      ],
    );
  }
}
