import 'package:material_ui/material_ui.dart';

import '../../../theme/app_motion.dart';
import '../hooks/use_intro_skip_fade.dart';

/// Le noir qui éteint l'image avant que l'intro ne se passe : au-dessus de la
/// vidéo et de ses sous-titres, sous la pastille et tout le chrome.
///
/// Un aplat dont l'opacité change, pas une image qu'on assombrit : la vidéo
/// est parfois une surface du système, sous la fenêtre de l'app (mpv sous
/// Windows, la `SurfaceView` d'Android, le `<video>` d'un navigateur), que
/// Flutter ne peut que recouvrir. Ni `Opacity` ni calque à part : un rectangle
/// par image, et rien du tout hors fondu.
class IntroFadeVeil extends StatefulWidget {
  const IntroFadeVeil({super.key, required this.fade});

  final IntroSkipFade fade;

  @override
  State<IntroFadeVeil> createState() => _IntroFadeVeilState();
}

class _IntroFadeVeilState extends State<IntroFadeVeil>
    with SingleTickerProviderStateMixin {
  // Un contrôleur plutôt qu'une animation implicite : pressée en plein fondu,
  // la pastille demande le même noir plus vite, et une animation implicite
  // dont la cible n'a pas changé garde la durée de la première demande.
  late final AnimationController _opacity = AnimationController(
    vsync: this,
    value: _targetOf(widget.fade.veil.value),
  );

  static double _targetOf(IntroVeil veil) => veil.dark ? 1 : 0;

  @override
  void initState() {
    super.initState();
    widget.fade.veil.addListener(_follow);
  }

  @override
  void didUpdateWidget(IntroFadeVeil oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fade == oldWidget.fade) return;
    oldWidget.fade.veil.removeListener(_follow);
    widget.fade.veil.addListener(_follow);
    _follow();
  }

  void _follow() {
    final veil = widget.fade.veil.value;
    if (veil.over == Duration.zero) {
      _opacity.value = _targetOf(veil);
      return;
    }
    _opacity.animateTo(
      _targetOf(veil),
      duration: veil.over,
      // La courbe d'un fondu plein écran : elle part et se pose en douceur.
      curve: AppMotion.revealFade,
    );
  }

  @override
  void dispose() {
    widget.fade.veil.removeListener(_follow);
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _opacity,
        builder: (context, _) => _opacity.value <= 0
            ? const SizedBox.shrink()
            : ColoredBox(
                key: const ValueKey('intro-fade-veil'),
                color: Colors.black.withValues(alpha: _opacity.value),
              ),
      ),
    );
  }
}
