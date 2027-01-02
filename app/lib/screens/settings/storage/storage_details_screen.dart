import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../tv/tv_mode.dart';
import '../../../tv/tv_touchpad_pace.dart';
import 'storage_browser.dart';
import 'storage_delete_dialog.dart';
import 'storage_detail_view.dart';
import 'storage_open_title.dart';
import 'storage_task_route.dart';

/// La fiche d'un titre en écran poussé : sur un téléphone, une petite fenêtre
/// ou un téléviseur, là où elle ne tient pas à côté de la liste.
class StorageDetailsScreen extends StatefulWidget {
  const StorageDetailsScreen({
    super.key,
    required this.item,
    required this.kind,
    required this.requestsAvailable,
    required this.trackingChoice,
    required this.read,
    required this.delete,
    required this.onDeleted,
    required this.onSeasonDeleted,
    required this.onFailed,
    required this.onOpenTitle,
    this.blocked,
  });

  final String? blocked;

  final StorageItem item;
  final StorageKindWeight kind;
  final bool requestsAvailable;
  final bool trackingChoice;
  final StorageDetailsReader read;
  final StorageDelete delete;
  final VoidCallback onDeleted;
  final VoidCallback onSeasonDeleted;
  final VoidCallback onFailed;
  final StorageTitleOpener onOpenTitle;

  /// Sous cette largeur, l'image monte sous la barre d'état et le retour se
  /// pose dessus. Au-delà, étirée, elle prendrait la moitié de l'écran.
  static const double immersiveUnder = 600;

  @override
  State<StorageDetailsScreen> createState() => _StorageDetailsScreenState();
}

class _StorageDetailsScreenState extends State<StorageDetailsScreen> {
  final GlobalKey<StorageDetailViewState> _viewKey = GlobalKey();

  void _deleted() {
    if (mounted) {
      closeStorageRoute(Navigator.of(context), ModalRoute.of(context));
    }
    widget.onDeleted();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final immersive = !TvScope.of(context) &&
        size.width < StorageDetailsScreen.immersiveUnder;
    return immersive ? _immersive(context, size) : _framed();
  }

  Widget _immersive(BuildContext context, Size size) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: SafeArea(
              top: false,
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                // Un petit téléphone garde les deux tiers de sa hauteur au
                // contenu.
                child: _view((size.height * 0.39).clamp(220.0, 330.0)),
              ),
            ),
          ),
          Positioned(
            left: 12,
            top: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: () => unawaited(Navigator.of(context).maybePop()),
                  style: IconButton.styleFrom(
                    backgroundColor:
                        AppColors.background.withValues(alpha: 0.55),
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(AppIcons.back, size: 18),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _framed() {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(widget.item.title),
        actions: [
          IconButton(
            tooltip: tr('Actualiser'),
            onPressed: () {
              final view = _viewKey.currentState;
              if (view != null) unawaited(view.reload());
            },
            icon: const Icon(AppIcons.refresh, size: 20),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: TvTouchpadPace.precise(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: _view(260),
            ),
          ),
        ),
      ),
    );
  }

  Widget _view(double heroHeight) => StorageDetailView(
        key: _viewKey,
        item: widget.item,
        kind: widget.kind,
        requestsAvailable: widget.requestsAvailable,
        trackingChoice: widget.trackingChoice,
        read: widget.read,
        delete: widget.delete,
        onDeleted: _deleted,
        onSeasonDeleted: widget.onSeasonDeleted,
        onFailed: widget.onFailed,
        onOpenTitle: widget.onOpenTitle,
        blocked: widget.blocked,
        background: AppColors.background,
        heroHeight: heroHeight,
      );
}
