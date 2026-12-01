import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../tv/tv_touchpad_pace.dart';
import 'storage_delete_dialog.dart';
import 'storage_detail_view.dart';
import 'storage_task_route.dart';

/// Le détail d'un titre en écran poussé : sur un téléphone, une petite fenêtre
/// ou un téléviseur, là où il n'y a pas la place du volet.
class StorageDetailsScreen extends StatefulWidget {
  const StorageDetailsScreen({
    super.key,
    required this.item,
    required this.requestsAvailable,
    required this.trackingChoice,
    required this.read,
    required this.delete,
    required this.onDeleted,
    required this.onSeasonDeleted,
    required this.onFailed,
    this.blocked,
  });

  final String? blocked;

  final StorageItem item;
  final bool requestsAvailable;
  final bool trackingChoice;
  final StorageDetailsReader read;
  final StorageDelete delete;
  final VoidCallback onDeleted;
  final VoidCallback onSeasonDeleted;
  final VoidCallback onFailed;

  @override
  State<StorageDetailsScreen> createState() => _StorageDetailsScreenState();
}

class _StorageDetailsScreenState extends State<StorageDetailsScreen> {
  final GlobalKey<StorageDetailViewState> _view = GlobalKey();

  void _deleted() {
    if (mounted) {
      closeStorageRoute(Navigator.of(context), ModalRoute.of(context));
    }
    widget.onDeleted();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(widget.item.title),
        actions: [
          IconButton(
            tooltip: tr('Actualiser'),
            onPressed: () {
              final view = _view.currentState;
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
              child: StorageDetailView(
                key: _view,
                item: widget.item,
                requestsAvailable: widget.requestsAvailable,
                trackingChoice: widget.trackingChoice,
                read: widget.read,
                delete: widget.delete,
                onDeleted: _deleted,
                onSeasonDeleted: widget.onSeasonDeleted,
                onFailed: widget.onFailed,
                blocked: widget.blocked,
                background: AppColors.background,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
