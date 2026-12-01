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
class IntroFadeVeil extends StatelessWidget {
  const IntroFadeVeil({super.key, required this.fade});

  final IntroSkipFade fade;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<IntroVeil>(
        valueListenable: fade.veil,
        builder: (context, veil, _) => TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: veil.dark ? 1 : 0),
          duration: veil.over,
          // La courbe d'un fondu plein écran : elle part et se pose en douceur.
          curve: AppMotion.revealFade,
          builder: (context, opacity, _) => opacity <= 0
              ? const SizedBox.shrink()
              : ColoredBox(
                  key: const ValueKey('intro-fade-veil'),
                  color: Colors.black.withValues(alpha: opacity),
                ),
        ),
      ),
    );
  }
}
