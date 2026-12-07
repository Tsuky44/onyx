import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../models/watch_list.dart';
import '../../../providers/watch_lists_provider.dart';
import '../../../theme/app_motion.dart';
import '../list_section_actions.dart';
import '../widgets/list_sections_sliver.dart';
import 'drag_auto_scroll.dart';
import 'layout_shift.dart';
import 'list_drag_board.dart';

/// Ce qui vit le temps qu'une liste se range : le plateau qui suit le titre
/// glissé, le défilement aux bords, les places d'où les affiches glissent, et
/// la catégorie dont on écrit le nom. L'écran lui donne sa page et ses
/// actions ; elle lui rend l'[organizer] que la grille attend.
class ListOrganizeSession {
  ListOrganizeSession({
    required State state,
    required ScrollController scroll,
    required WatchListsProvider provider,
    required ListSectionActions actions,
    required this.listId,
    required VoidCallback onChanged,
  })  : _state = state,
        _scroll = scroll,
        _provider = provider,
        _actions = actions,
        _onChanged = onChanged,
        _dragScroll = DragAutoScroll(scroll),
        shift = LayoutShift(scroll) {
    // La page qui défile sous un titre tenu immobile change ce qu'il vise.
    _scroll.addListener(board.refresh);
  }

  final State _state;
  final ScrollController _scroll;
  final WatchListsProvider _provider;
  final ListSectionActions _actions;
  final VoidCallback _onChanged;
  final DragAutoScroll _dragScroll;
  final int listId;

  final ListDragBoard board = ListDragBoard();
  final LayoutShift shift;

  /// La catégorie dont on écrit le nom dans son en-tête : celle qu'on vient
  /// de créer, ou celle qu'on renomme.
  int? _editing;

  /// On range, ou non : hors du rangement, une catégorie créée entre-temps
  /// ne s'ouvre pas à la saisie.
  bool active = false;

  List<WatchListSection> get _sections =>
      _provider.detail(listId)?.sections ?? const <WatchListSection>[];

  /// Entrer dans le rangement, ou en sortir : rien n'est tenu, rien ne
  /// s'écrit.
  void reset({required bool active}) {
    this.active = active;
    _dragScroll.stop();
    _editing = null;
  }

  void dispose() {
    _scroll.removeListener(board.refresh);
    _dragScroll.dispose();
    board.dispose();
  }

  ListOrganizer organizer() => ListOrganizer(
        board: board,
        shift: shift,
        editingSectionId: _editing,
        onMoveSection: (section, delta) =>
            _actions.move(_sections, section, delta),
        onRenameSection: (section) => _edit(section.id),
        onNameSubmitted: _submitName,
        onDeleteSection: _actions.delete,
        onNewSection: newSection,
        onDragMove: _onDragMove,
        onDragEnd: _onDragEnd,
      );

  /// « Nouvelle catégorie » : elle existe tout de suite, sous un nom proposé
  /// qu'on corrige sur place.
  Future<void> newSection() async {
    final created = await _actions.createNamed(_sections);
    if (created != null) _edit(created.id);
  }

  /// Ouvre le nom de la catégorie [sectionId] à la saisie et la fait venir à
  /// l'écran : celle qu'on crée naît au bas des catégories, parfois loin.
  void _edit(int sectionId) {
    if (!_state.mounted || !active) return;
    _editing = sectionId;
    _onChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final header = board.zoneContext(sectionId);
      if (header == null || !header.mounted || !_state.mounted) return;
      final box = header.findRenderObject();
      if (box == null || !_scroll.hasClients) return;
      // Le défilement de la page elle-même, pas un `ensureVisible` : celui-là
      // est le geste de dpad, et le mode Organiser n'existe pas sous dpad.
      final position = _scroll.position;
      final target = RenderAbstractViewport.of(box)
          .getOffsetToReveal(box, 0.3)
          .offset
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      final duration = AppMotion.move(_state.context);
      if (duration == Duration.zero) {
        position.jumpTo(target);
      } else {
        position.animateTo(target, duration: duration, curve: AppMotion.curve);
      }
    });
  }

  void _submitName(WatchListSection section, String? name) {
    if (_editing == section.id && _state.mounted) {
      _editing = null;
      _onChanged();
    }
    if (name != null) _actions.renameTo(section, name);
  }

  void _onDragMove(Offset at) {
    board.move(at);
    if (_state.mounted) {
      _dragScroll.update(at.dy, MediaQuery.sizeOf(_state.context).height);
    }
  }

  /// Le titre est lâché : il rejoint sa place depuis le pointeur, là où le
  /// plateau dit qu'il tombe. Lâché là où il était, il y revient.
  Future<void> _onDragEnd(int itemId, Offset from) async {
    _dragScroll.stop();
    final target = board.finish();
    shift.startFrom(itemId, from);
    if (target == null || !target.moves) return;
    if (target.newSection) {
      final created = await _actions.createWith(_sections, itemId);
      if (created != null) _edit(created.id);
      return;
    }
    final items = _provider.detail(listId)?.items ?? const <WatchListItem>[];
    await _actions.drop(items, itemId, target.sectionId,
        beforeId: target.beforeId);
  }
}
