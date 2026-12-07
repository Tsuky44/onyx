import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../providers/watch_lists_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/filter_panel/onyx_filter_dock.dart';
import '../../../widgets/global/onyx_panel_surface.dart';
import 'list_assistant_panel.dart';
import 'list_assistant_session.dart';

/// Pose l'assistant d'une liste là où l'écran a de la place : un volet à
/// droite de la page sur grand écran, qui laisse la liste visible et
/// cliquable à côté, une feuille de toute la hauteur sur téléphone (ADR
/// 2026-12-07-fytroz-un-assistant-compose-une-liste).
///
/// La conversation vit ici, pas dans le panneau : le fermer puis le rouvrir,
/// ou tourner l'appareil, ne l'efface pas tant que la liste reste ouverte.
class ListAssistantHost extends StatefulWidget {
  const ListAssistantHost({
    super.key,
    required this.listId,
    required this.listName,
    required this.child,
  });

  final int listId;
  final String listName;

  /// La page de la liste.
  final Widget child;

  /// La largeur du volet sur grand écran.
  static const double panelWidth = 440;

  @override
  State<ListAssistantHost> createState() => ListAssistantHostState();
}

class ListAssistantHostState extends State<ListAssistantHost> {
  ListAssistantSession? _session;
  bool _docked = false;

  ListAssistantSession get _conversation => _session ??= ListAssistantSession(
        listId: widget.listId,
        provider: context.read<WatchListsProvider>(),
      );

  /// Ouvre l'assistant, ou le referme s'il est déjà posé à côté de la page.
  void toggle() {
    if (_docked) {
      setState(() => _docked = false);
      return;
    }
    if (AppLayout.isCompact(context)) {
      _openSheet();
      return;
    }
    setState(() => _docked = true);
  }

  Future<void> _openSheet() {
    final session = _conversation;
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Padding(
        // Le clavier pousse le champ au lieu de le recouvrir.
        padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: FractionallySizedBox(
          heightFactor: 0.92,
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListAssistantPanel(
              session: session,
              listName: widget.listName,
              onClose: () => Navigator.of(sheetContext).pop(),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Une fenêtre rétrécie jusqu'au téléphone n'a plus la place d'un volet :
    // il se range, la conversation reste.
    final docked = _docked && !AppLayout.isCompact(context);
    return OnyxFilterDock(
      page: widget.child,
      width: ListAssistantHost.panelWidth,
      top: MediaQuery.paddingOf(context).top + OnyxFilterDock.margin,
      onDismiss: () => setState(() => _docked = false),
      panel: docked
          ? OnyxPanelSurface(
              key: const ValueKey('list-assistant'),
              child: Material(
                type: MaterialType.transparency,
                child: ListAssistantPanel(
                  session: _conversation,
                  listName: widget.listName,
                  onClose: () => setState(() => _docked = false),
                ),
              ),
            )
          : null,
    );
  }
}
