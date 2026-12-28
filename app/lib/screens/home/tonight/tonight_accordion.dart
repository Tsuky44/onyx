import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../models/media.dart';
import '../../../models/tonight_idea.dart';
import '../../../providers/tonight_provider.dart';
import '../../../theme/app_motion.dart';
import 'tonight_panel.dart';

/// Les idées d'un grand écran : une ouverte en grand, les autres repliées à côté.
class TonightAccordion extends StatefulWidget {
  const TonightAccordion({
    super.key,
    required this.ideas,
    required this.tonight,
    required this.isTv,
    required this.onPlay,
    required this.onOpen,
  });

  final List<TonightIdea> ideas;
  final TonightProvider tonight;
  final bool isTv;
  final void Function(Media title) onPlay;
  final void Function(Media title) onOpen;

  /// Au-delà, une idée seule prendrait l'écran entier.
  static const double soloWidth = 960;

  @override
  State<TonightAccordion> createState() => _TonightAccordionState();
}

class _TonightAccordionState extends State<TonightAccordion> {
  static const double _gap = 14;

  int _open = 0;
  double? _width;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _panels);

  Widget _panels(BuildContext context, BoxConstraints box) {
    final ideas = widget.ideas;
    final width = box.maxWidth;
    // Une fenêtre qu'on redimensionne garde ses panneaux calés au bord.
    final resized = _width != width;
    _width = width;

    // La dernière idée a pu partir sans être remplacée.
    final open = math.min(_open, ideas.length - 1);
    final folded = (width * 0.13).clamp(96.0, 190.0);
    final wide = ideas.length == 1
        ? math.min(width, TonightAccordion.soloWidth)
        : width - (folded + _gap) * (ideas.length - 1);
    final least = TonightPanel.stacksButtons(context, wide) ? 380.0 : 330.0;
    final height = (wide * 9 / 16).clamp(least, 440.0) +
        TonightPanel.extraHeight(context);

    return SizedBox(
      height: height,
      child: Stack(
        children: [
          for (final (place, idea) in ideas.indexed)
            AnimatedPositioned(
              // Le panneau est celui d'une place, pas d'un titre : il reste là
              // pendant que l'idée change.
              key: ValueKey(place),
              duration: resized
                  ? Duration.zero
                  : AppMotion.move(context, AppMotion.unfold),
              curve: AppMotion.curve,
              left: place * (folded + _gap) +
                  (place > open ? wide - folded : 0),
              top: 0,
              bottom: 0,
              width: place == open ? wide : folded,
              child: TonightPanel(
                idea: idea,
                tonight: widget.tonight,
                size: Size(wide, height),
                isTv: widget.isTv,
                onPlay: widget.onPlay,
                onOpen: widget.onOpen,
                open: place == open,
                onWake: () => setState(() => _open = place),
              ),
            ),
        ],
      ),
    );
  }
}
