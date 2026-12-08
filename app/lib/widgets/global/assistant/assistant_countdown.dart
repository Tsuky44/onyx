import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../screens/player/widgets/onyx/onyx_capsule_button.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import 'assistant_wait.dart';

/// Le décompte d'une demande qui attend son tour (ADR
/// 2026-12-08-fytroz-l-assistant-attend-son-tour) : un anneau qui se vide
/// d'une seconde à l'autre, et les secondes qui défilent au milieu. Le
/// toucher annule l'envoi automatique ; le texte reste dans le champ.
class AssistantCountdownRing extends StatelessWidget {
  const AssistantCountdownRing({
    super.key,
    required this.wait,
    this.size = 44,
  });

  final AssistantWait wait;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: wait,
      builder: (context, _) {
        final seconds = wait.secondsLeft;
        return Tooltip(
          message: tr('Annuler l’envoi automatique'),
          child: Semantics(
            button: true,
            label: trPlural(
              seconds,
              'Envoi automatique dans {0} seconde',
              'Envoi automatique dans {0} secondes',
            ),
            child: InkResponse(
              onTap: wait.cancel,
              radius: size / 2,
              child: SizedBox.square(
                dimension: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // L'anneau glisse d'une seconde à la suivante plutôt que
                    // de sauter ; sous « réduire les animations », il saute.
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: 1 - wait.progress),
                      duration: AppMotion.move(
                          context, const Duration(seconds: 1)),
                      curve: Curves.linear,
                      builder: (context, left, _) => CustomPaint(
                        size: Size.square(size),
                        painter: _RingPainter(
                          left: left,
                          stroke: math.max(2.5, size / 14),
                        ),
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: AppMotion.move(context),
                      transitionBuilder: (child, animation) =>
                          FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, 0.45),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: Text(
                        '$seconds',
                        key: ValueKey(seconds),
                        style: TextStyle(
                          fontSize: size * 0.32,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.left, required this.stroke});

  /// La part de l'attente qui reste, de 0 à 1.
  final double left;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawCircle(
      rect.center,
      rect.width / 2,
      Paint()..color = AppColors.surfaceHover,
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * left.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.left != left || old.stroke != stroke;
}

/// Le bouton d'envoi d'une conversation : il envoie, et le temps qu'une
/// demande attend son tour, il devient le décompte.
class AssistantSendButton extends StatelessWidget {
  const AssistantSendButton({
    super.key,
    required this.wait,
    required this.enabled,
    required this.onSend,
    this.size = 44,
  });

  final AssistantWait wait;
  final bool enabled;
  final VoidCallback onSend;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: wait,
      builder: (context, _) => AnimatedSwitcher(
        duration: AppMotion.fade(context),
        child: wait.active
            ? AssistantCountdownRing(
                key: const ValueKey('countdown'), wait: wait, size: size)
            : SizedBox.square(
                key: const ValueKey('send'),
                dimension: size,
                child: IconButton.filled(
                  onPressed: enabled ? onSend : null,
                  tooltip: tr('Envoyer'),
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  icon: const Icon(AppIcons.moveUp),
                ),
              ),
      ),
    );
  }
}

/// Dans la conversation, la demande qui attend son tour : pourquoi, dans
/// combien de temps elle part, et qu'on peut la retoucher dans le champ.
class AssistantWaiting extends StatelessWidget {
  const AssistantWaiting({super.key, required this.wait});

  final AssistantWait wait;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: wait,
      builder: (context, _) {
        if (!wait.active) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AssistantCountdownRing(wait: wait, size: 40),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('En file d’attente'),
                      style: const TextStyle(
                        fontSize: AppType.subhead,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      trPlural(
                        wait.secondsLeft,
                        'Le service sans clé espace ses réponses : ta demande '
                            'part seule dans {0} seconde. Tu peux la retoucher '
                            'dans le champ d’ici là.',
                        'Le service sans clé espace ses réponses : ta demande '
                            'part seule dans {0} secondes. Tu peux la retoucher '
                            'dans le champ d’ici là.',
                      ),
                      style: const TextStyle(
                        fontSize: AppType.footnote,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              OnyxCapsuleButton(label: tr('Annuler'), onPressed: wait.cancel),
            ],
          ),
        );
      },
    );
  }
}
