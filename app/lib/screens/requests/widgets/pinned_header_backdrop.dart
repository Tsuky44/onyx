import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';

/// Le fond de l'en-tête épinglé de l'onglet Demandes : la couleur de la page,
/// qui s'efface sur ses derniers pixels pour que les affiches passent dessous
/// sans arête franche, comme la frise du calendrier.
class PinnedHeaderBackdrop extends StatelessWidget {
  const PinnedHeaderBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.background,
            AppColors.background,
            AppColors.background.withValues(alpha: 0),
          ],
          stops: const [0, 0.86, 1],
        ),
      ),
      child: child,
    );
  }
}
