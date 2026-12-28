import 'package:material_ui/material_ui.dart';

import '../../../models/media.dart';
import '../../../models/tonight_idea.dart';
import '../../../providers/tonight_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import 'tonight_panel.dart';

/// Les idées d'un téléphone : de grandes cartes à faire glisser. Le bord de la
/// suivante dépasse, on voit qu'il y en a d'autres.
class TonightCarousel extends StatefulWidget {
  const TonightCarousel({
    super.key,
    required this.ideas,
    required this.tonight,
    required this.margin,
    required this.onPlay,
    required this.onOpen,
  });

  final List<TonightIdea> ideas;
  final TonightProvider tonight;

  /// La marge de la page, où la première carte se cale.
  final double margin;
  final void Function(Media title) onPlay;
  final void Function(Media title) onOpen;

  @override
  State<TonightCarousel> createState() => _TonightCarouselState();
}

class _TonightCarouselState extends State<TonightCarousel> {
  static const double _gap = 12;
  static const double _share = 0.92;

  final PageController _pages = PageController(viewportFraction: _share);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  double get _page =>
      _pages.hasClients && _pages.position.haveDimensions ? _pages.page! : 0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _cards);

  Widget _cards(BuildContext context, BoxConstraints box) {
    final ideas = widget.ideas;
    final alone = ideas.length == 1;
    final width = alone
        ? box.maxWidth - 2 * widget.margin
        : (box.maxWidth - widget.margin) * _share - _gap;
    final height = (width * 1.42).clamp(400.0, 500.0) +
        TonightPanel.extraHeight(context);
    final size = Size(width, height);

    TonightPanel panel(int place) => TonightPanel(
          idea: ideas[place],
          tonight: widget.tonight,
          size: size,
          isTv: false,
          onPlay: widget.onPlay,
          onOpen: widget.onOpen,
          drift: alone ? null : _pages,
          driftOffset:
              alone ? null : () => (_page - place).clamp(-1.0, 1.0).toDouble(),
        );

    if (alone) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.margin),
        child: SizedBox(height: height, child: panel(0)),
      );
    }
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.only(left: widget.margin),
          child: SizedBox(
            height: height,
            child: PageView.builder(
              controller: _pages,
              padEnds: false,
              // La carte quittée finit de sortir par la marge.
              clipBehavior: Clip.none,
              // Les voisines sont prêtes, image comprise, avant le geste.
              allowImplicitScrolling: true,
              itemCount: ideas.length,
              itemBuilder: (context, place) => Padding(
                padding: const EdgeInsets.only(right: _gap),
                child: panel(place),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        ListenableBuilder(
          listenable: _pages,
          builder: (context, _) =>
              _Dots(count: ideas.length, current: _page.round()),
        ),
      ],
    );
  }
}

/// Où l'on en est dans les cartes.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var place = 0; place < count; place++)
            AnimatedContainer(
              duration: AppMotion.move(context),
              curve: AppMotion.curve,
              margin: const EdgeInsets.symmetric(horizontal: 3.5),
              width: place == current ? 22 : 7,
              height: 7,
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: place == current
                    ? AppColors.textPrimary
                    : AppColors.textMuted,
              ),
            ),
        ],
      );
}
