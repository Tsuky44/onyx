import 'package:material_ui/material_ui.dart';

import '../../../theme/app_motion.dart';

/// La fiche à côté de la liste : d'un titre à l'autre, un simple fondu. Sous
/// « réduire les animations », elle change d'un coup.
class StorageDetailFade extends StatelessWidget {
  const StorageDetailFade({super.key, required this.child});

  /// Porte en clé ce qu'il montre : c'est elle qui dit quand fondre.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduced(context)) return child;
    return AnimatedSwitcher(
      duration: AppMotion.fade(context, AppMotion.micro),
      switchInCurve: AppMotion.curve,
      switchOutCurve: AppMotion.curve.flipped,
      // Sans clé, contrairement au fondu par défaut : revenir sur un titre dont
      // le fondu n'est pas fini mettrait deux fois la même clé côte à côte.
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      // Le contenu qui s'efface ne répond plus, au doigt comme au clavier :
      // son « Supprimer » viserait l'ancien titre. Les deux gardent le même
      // emballage, pour que l'ancien ne soit pas reconstruit (et relu chez le
      // serveur) en changeant de rôle.
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [
          for (final child in previous) _layer(child, leaving: true),
          if (current != null) _layer(current, leaving: false),
        ],
      ),
      child: child,
    );
  }

  static Widget _layer(Widget child, {required bool leaving}) => IgnorePointer(
        key: child.key,
        ignoring: leaving,
        child: ExcludeFocus(excluding: leaving, child: child),
      );
}
