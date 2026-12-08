import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../providers/watch_lists_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../utils/responsive.dart';
import 'list_assistant_panel.dart';
import 'list_assistant_session.dart';

/// Ouvre l'assistant d'une liste : une page entière sur grand écran, une
/// feuille de toute la hauteur sur téléphone (ADR
/// 2026-12-08-fytroz-l-assistant-prend-tout-l-ecran, qui remplace le volet
/// posé à droite de la liste par l'ADR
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

  @override
  State<ListAssistantHost> createState() => ListAssistantHostState();
}

class ListAssistantHostState extends State<ListAssistantHost> {
  ListAssistantSession? _session;
  bool _open = false;

  ListAssistantSession get _conversation => _session ??= ListAssistantSession(
        listId: widget.listId,
        provider: context.read<WatchListsProvider>(),
      );

  /// Ouvre l'assistant. Déjà ouvert, il est au premier plan : rien à faire.
  void toggle() {
    if (_open) return;
    _open = true;
    final shown = AppLayout.isCompact(context) ? _openSheet() : _openPage();
    shown.whenComplete(() => _open = false);
  }

  Future<void> _openPage() {
    final session = _conversation;
    return Navigator.of(context).push(PageRouteBuilder<void>(
      transitionDuration: AppMotion.fade(context, AppMotion.reveal),
      reverseTransitionDuration: AppMotion.fade(context),
      pageBuilder: (pageContext, _, __) => Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: ListAssistantPanel(
            session: session,
            listName: widget.listName,
            fullScreen: true,
            onClose: () => Navigator.of(pageContext).pop(),
          ),
        ),
      ),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: AppMotion.revealFade),
        child: child,
      ),
    ));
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
          heightFactor: 0.94,
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.background,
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
  Widget build(BuildContext context) => widget.child;
}
