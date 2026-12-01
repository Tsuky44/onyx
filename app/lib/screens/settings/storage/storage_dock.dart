import 'package:material_ui/material_ui.dart';

import '../../../theme/app_motion.dart';

/// La liste et, à sa droite, le volet du titre ouvert.
///
/// Le volet glisse depuis le bord droit en se montrant, et la liste lui cède sa
/// place au même rythme. Seule la largeur de la liste change d'une image à
/// l'autre : son widget reste le même, rien n'y est reconstruit.
class StorageDock extends StatefulWidget {
  const StorageDock({
    super.key,
    required this.list,
    required this.panel,
    required this.panelWidth,
    this.instant = false,
  });

  final Widget list;

  /// Nul : fermé. Le dernier volet reste affiché le temps de partir.
  final Widget? panel;
  final double panelWidth;

  /// Sans mouvement : la fenêtre n'a plus la place du volet, et le laisser
  /// partir en douceur écraserait la liste.
  final bool instant;

  @override
  State<StorageDock> createState() => _StorageDockState();
}

class _StorageDockState extends State<StorageDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _shown;

  /// Le volet qui s'en va. Il ne répond plus : un appui de trop pendant qu'il
  /// part tomberait sur « Supprimer ».
  Widget? _leaving;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.emphasis,
      reverseDuration: AppMotion.standard,
      value: widget.panel == null ? 0 : 1,
    )..addStatusListener(_onStatus);
    _shown = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.curve,
      reverseCurve: AppMotion.curve.flipped,
    );
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || _leaving == null) return;
    setState(() => _leaving = null);
  }

  @override
  void didUpdateWidget(StorageDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    final open = widget.panel != null;
    if (open == (oldWidget.panel != null)) return;
    if (widget.instant || AppMotion.reduced(context)) {
      _leaving = null;
      _controller.value = open ? 1 : 0;
    } else if (open) {
      _leaving = null;
      _controller.forward();
    } else {
      _leaving = oldWidget.panel;
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _shown.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final leaving = widget.panel == null;
    final panel = widget.panel ?? _leaving;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: widget.list),
        if (panel != null)
          AnimatedBuilder(
            animation: _shown,
            // Toujours mis en page à sa largeur entière, calé à gauche de la
            // place qu'il a déjà : son texte ne se replie pas en route.
            builder: (context, child) => ClipRect(
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: _shown.value,
                child: child,
              ),
            ),
            child: FadeTransition(
              opacity: _shown,
              child: SizedBox(
                width: widget.panelWidth,
                height: double.infinity,
                child: IgnorePointer(
                  ignoring: leaving,
                  child: ExcludeFocus(excluding: leaving, child: panel),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Le contenu du volet : d'un titre à l'autre, un simple fondu, sans rejouer
/// l'ouverture. Sous « réduire les animations », il change d'un coup.
class StorageDockContent extends StatelessWidget {
  const StorageDockContent({super.key, required this.child});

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
