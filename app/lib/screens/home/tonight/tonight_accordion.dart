import 'dart:async';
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

  /// Une image large est en 16:9 : plus étiré que cela, le panneau ouvert n'en
  /// montrait qu'une tranche (7,6:1 sur une fenêtre de 3 800 px).
  static const double _stretch = 2.8;

  /// Une bande repliée reste nettement plus étroite que le panneau ouvert.
  static const double _foldedShare = 0.6;

  /// Jusqu'où l'accordéon monte. Un grand écran lui donne la hauteur du bandeau
  /// du haut, pas beaucoup plus : la rangée suivante doit rester en vue.
  static double _tallest(BuildContext context) =>
      (MediaQuery.sizeOf(context).height * 0.4).clamp(440.0, 640.0);

  int _open = 0;
  double? _width;

  /// « Regarder » de chaque place.
  final List<FocusNode> _plays = [];

  /// La télécommande était déjà sur l'un des panneaux.
  bool _focusInside = false;

  @override
  void dispose() {
    for (final play in _plays) {
      play.dispose();
    }
    super.dispose();
  }

  FocusNode _playAt(int place) {
    while (_plays.length <= place) {
      _plays.add(FocusNode(debugLabel: 'tonight-play'));
    }
    return _plays[place];
  }

  /// L'arrivée et le panneau atteint se signalent ensemble, sans ordre garanti :
  /// « déjà là » ne compte qu'une fois les deux passés.
  void _onFocusInside(bool inside) {
    if (!inside) {
      _focusInside = false;
      return;
    }
    scheduleMicrotask(() => _focusInside = true);
  }

  /// La télécommande atteint le panneau replié de [place] : il s'ouvre, et le
  /// focus passe à son « Regarder », atteignable une fois le panneau ouvert.
  ///
  /// Venue d'une autre rangée, elle rejoint l'idée déjà ouverte : une bande est
  /// plus haute que « Regarder », donc plus proche, et entrer changeait d'idée.
  void _reach(int place) {
    if (!_focusInside) {
      _playAt(math.min(_open, widget.ideas.length - 1)).requestFocus();
      return;
    }
    setState(() => _open = place);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _open == place) _playAt(place).requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onFocusChange: _onFocusInside,
        child: LayoutBuilder(builder: _panels),
      );

  Widget _panels(BuildContext context, BoxConstraints box) {
    final ideas = widget.ideas;
    final width = box.maxWidth;
    // Une fenêtre qu'on redimensionne garde ses panneaux calés au bord.
    final resized = _width != width;
    _width = width;

    // La dernière idée a pu partir sans être remplacée.
    final open = math.min(_open, ideas.length - 1);
    final others = ideas.length - 1;
    final shared = width - _gap * others;
    final band = (width * 0.13).clamp(96.0, 190.0);
    final tallest = _tallest(context);
    // La place qu'un grand écran a de trop va aux bandes, pas au panneau ouvert.
    final wide = others == 0
        ? math.min(width, TonightAccordion.soloWidth)
        : math.min(
            shared - band * others,
            math.max(_stretch * tallest, shared / (1 + _foldedShare * others)),
          );
    final folded = others == 0 ? band : (shared - wide) / others;
    final least = TonightPanel.stacksButtons(context, wide) ? 380.0 : 330.0;
    final height = (wide * 9 / 16).clamp(least, tallest) +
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
                foldedWidth: folded,
                isTv: widget.isTv,
                onPlay: widget.onPlay,
                onOpen: widget.onOpen,
                open: place == open,
                onWake: () => setState(() => _open = place),
                onReach: () => _reach(place),
                playFocus: _playAt(place),
              ),
            ),
        ],
      ),
    );
  }
}
