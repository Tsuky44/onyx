import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../../widgets/global/poster_card.dart';
import '../../player/widgets/onyx/onyx_chrome_theme.dart';
import '../hooks/layout_shift.dart';
import '../hooks/list_drag_board.dart';
import '../list_drop_target.dart';

/// Une affiche qu'on saisit pour la ranger. À la souris elle part dès qu'on la
/// tire ; au doigt après un court appui, pour que la page défile encore sous
/// le pouce. C'est le pointeur qui décide, pas l'appareil : un navigateur sur
/// un téléphone se range au doigt, un portable tactile des deux façons.
///
/// L'affiche ne reçoit pas le titre qu'on lâche : le plateau ([ListDragBoard])
/// calcule la cible à partir du pointeur, et l'affiche ne fait que montrer le
/// filet d'insertion quand c'est à côté d'elle qu'il se posera.
class ListDragTile extends StatefulWidget {
  const ListDragTile({
    super.key,
    required this.itemId,
    required this.title,
    required this.posterUrl,
    required this.board,
    required this.shift,
    required this.gap,
    required this.onDragMove,
    required this.onDragEnd,
    required this.child,
  });

  final int itemId;
  final String title;
  final String? posterUrl;
  final ListDragBoard board;
  final LayoutShift shift;

  /// L'écart entre deux affiches de la grille : le filet se pose en son
  /// milieu.
  final double gap;
  final ValueChanged<Offset> onDragMove;
  final void Function(int itemId, Offset from) onDragEnd;
  final Widget child;

  /// L'appui qui saisit une affiche au doigt. Plus court que l'appui long du
  /// système (500 ms) : ici il ne concurrence aucun menu, seulement le
  /// défilement.
  static const Duration touchDelay = Duration(milliseconds: 250);

  @override
  State<ListDragTile> createState() => _ListDragTileState();
}

class _ListDragTileState extends State<ListDragTile>
    with AutomaticKeepAliveClientMixin {
  bool _held = false;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    widget.board.addTile(widget.itemId, context);
    widget.board.dragging.addListener(_onDragging);
    _held = widget.board.dragging.value == widget.itemId;
  }

  @override
  void didUpdateWidget(ListDragTile old) {
    super.didUpdateWidget(old);
    if (old.board != widget.board || old.itemId != widget.itemId) {
      old.board.removeTile(old.itemId, context);
      old.board.dragging.removeListener(_onDragging);
      widget.board.addTile(widget.itemId, context);
      widget.board.dragging.addListener(_onDragging);
    }
  }

  @override
  void dispose() {
    widget.board.removeTile(widget.itemId, context);
    widget.board.dragging.removeListener(_onDragging);
    super.dispose();
  }

  void _onDragging() {
    final held = widget.board.dragging.value == widget.itemId;
    if (held == _held) return;
    setState(() => _held = held);
    updateKeepAlive();
  }

  /// Tenue, l'affiche reste montée même quand la page l'emporte hors de
  /// l'écran : c'est elle qui reçoit le mouvement du pointeur, et sans elle
  /// le glissé ne saurait plus où il est.
  @override
  bool get wantKeepAlive => _held;

  void _start() => widget.board.start(widget.itemId);

  void _update(DragUpdateDetails details) =>
      widget.onDragMove(details.globalPosition);

  // Aucune zone de dépôt ne reçoit le titre : Flutter appelle toujours
  // « annulé », et c'est la fin du glissé.
  void _end(Velocity _, Offset feedback) {
    // Le coin de l'affiche comme si elle était centrée sous le pointeur.
    widget.onDragEnd(
        widget.itemId, feedback - Offset(_size.width / 2, _size.height / 2));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final gap = widget.gap;
    final card = RepaintBoundary(
      child: AnimatedOpacity(
        opacity: _held ? 0.25 : 1,
        duration: const Duration(milliseconds: 120),
        child: widget.child,
      ),
    );
    final marked = ValueListenableBuilder<ListDropTarget?>(
      valueListenable: widget.board.target,
      child: card,
      builder: (context, target, card) {
        final moves = target != null && target.moves && !target.newSection;
        final after = moves && target.afterId == widget.itemId;
        final before =
            moves && target.afterId == null && target.beforeId == widget.itemId;
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            // La main ouverte dit que l'affiche se saisit.
            MouseRegion(cursor: SystemMouseCursors.grab, child: card),
            // Le filet dit entre quelles affiches le titre glissé se posera.
            if (before || after)
              Positioned(
                left: before ? -(gap / 2 + 1.5) : null,
                right: after ? -(gap / 2 + 1.5) : null,
                top: 0,
                bottom: 0,
                width: 3,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    key: ValueKey('drop-mark'),
                    decoration: BoxDecoration(
                      color: AppColors.focus,
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
    return ShiftedBox(
      id: widget.itemId,
      shift: widget.shift,
      child: LayoutBuilder(builder: (context, constraints) {
        _size = constraints.biggest;
        final feedback = _DragFeedback(
          size: _size,
          url: widget.posterUrl,
          title: widget.title,
        );
        // Deux saisies, une par pointeur : la souris d'abord, le doigt
        // autour. Chacune ignore l'autre pointeur.
        return _TouchDraggable(
          data: widget.itemId,
          feedback: feedback,
          onDragStarted: _start,
          onDragUpdate: _update,
          onDraggableCanceled: _end,
          child: _MouseDraggable(
            data: widget.itemId,
            feedback: feedback,
            onDragStarted: _start,
            onDragUpdate: _update,
            onDraggableCanceled: _end,
            child: marked,
          ),
        );
      }),
    );
  }
}

class _MouseDraggable extends Draggable<int> {
  const _MouseDraggable({
    required int super.data,
    required super.feedback,
    required super.onDragStarted,
    required super.onDragUpdate,
    required super.onDraggableCanceled,
    required super.child,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  MultiDragGestureRecognizer createRecognizer(
      GestureMultiDragStartCallback onStart) {
    return ImmediateMultiDragGestureRecognizer(
      supportedDevices: const {
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      },
    )..onStart = onStart;
  }
}

class _TouchDraggable extends Draggable<int> {
  const _TouchDraggable({
    required int super.data,
    required super.feedback,
    required super.onDragStarted,
    required super.onDragUpdate,
    required super.onDraggableCanceled,
    required super.child,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  MultiDragGestureRecognizer createRecognizer(
      GestureMultiDragStartCallback onStart) {
    return DelayedMultiDragGestureRecognizer(
      delay: ListDragTile.touchDelay,
      supportedDevices: const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      },
    )..onStart = (position) {
        // Le doigt sent que l'affiche est saisie, avant même qu'elle bouge.
        final drag = onStart(position);
        if (drag != null) HapticFeedback.selectionClick();
        return drag;
      };
  }
}

/// L'affiche sous le doigt pendant qu'on la glisse : la même, un peu plus
/// petite et levée par son ombre, pour qu'on voie où elle va se poser.
class _DragFeedback extends StatelessWidget {
  const _DragFeedback({
    required this.size,
    required this.url,
    required this.title,
  });

  final Size size;
  final String? url;
  final String title;

  static const double _scale = 0.8;

  @override
  Widget build(BuildContext context) {
    final width = size.width * _scale;
    final height = size.height * _scale;
    return Transform.translate(
      // Centrée sous le pointeur plutôt que pendue à son coin.
      offset: Offset(-width / 2, -height / 2),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(PosterCard.radius),
          boxShadow: const [
            BoxShadow(
              color: OnyxChromeTheme.glassShadow,
              blurRadius: 24,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(PosterCard.radius),
          child: url == null
              ? ColoredBox(
                  color: AppColors.surfaceHover,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(title,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: AppType.footnote,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.none)),
                    ),
                  ),
                )
              : AppNetworkImage(
                  url: url,
                  fit: BoxFit.cover,
                  decodeWidth: width,
                  placeholder: const ColoredBox(color: AppColors.surfaceHover),
                  errorWidget: const ColoredBox(color: AppColors.surfaceHover),
                ),
        ),
      ),
    );
  }
}
