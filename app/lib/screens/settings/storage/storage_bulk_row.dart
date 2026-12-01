import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import 'storage_bulk_delete.dart';
import 'storage_target.dart';

/// L'avancement d'une suppression groupée : « 3 / 12 », l'espace libéré, la
/// barre, et ce qui se fait à l'instant.
class StorageBulkProgress extends StatelessWidget {
  const StorageBulkProgress({
    super.key,
    required this.processed,
    required this.total,
    required this.freedBytes,
    required this.doing,
    required this.refused,
  });

  final int processed;
  final int total;
  final int freedBytes;
  final String doing;

  /// On a voulu fermer le volet pendant la suppression.
  final bool refused;

  @override
  Widget build(BuildContext context) {
    final freed = tr('{0} libérés', [formatBytes(freedBytes)]);
    final fraction = total == 0 ? 1.0 : processed / total;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: tr('{0} sur {1}', [processed, total]),
          value: freed,
          excludeSemantics: true,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text(
                '$processed / $total',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.headline,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                freed,
                style: const TextStyle(
                  color: AppColors.success,
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            // La barre glisse d'un titre au suivant ; sous « réduire les
            // animations », elle s'y pose.
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: fraction),
              duration: AppMotion.move(context, AppMotion.emphasis),
              curve: AppMotion.curve,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 10,
                color: AppColors.error,
                backgroundColor: AppColors.surfaceHover,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            doing,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.subhead,
              height: 1.4,
            ),
          ),
        ),
        if (refused) ...[
          const SizedBox(height: 4),
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              tr('La suppression continue : interrompez-la pour fermer.'),
              style: const TextStyle(
                color: AppColors.warning,
                fontSize: AppType.subhead,
                height: 1.4,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Un titre de la suppression groupée : où il en est et, s'il a échoué,
/// pourquoi.
class StorageBulkRow extends StatefulWidget {
  const StorageBulkRow({
    super.key,
    required this.item,
    required this.status,
    required this.reason,
    required this.readable,
  });

  final StorageItem item;

  /// Nul tant que la suppression n'a pas commencé : la ligne n'a pas d'état.
  final StorageDeleteStatus? status;
  final String? reason;

  /// La télécommande s'arrête sur la ligne. Faux pendant la suppression : le
  /// focus reste sur « Interrompre ».
  final bool readable;

  @override
  State<StorageBulkRow> createState() => _StorageBulkRowState();
}

class _StorageBulkRowState extends State<StorageBulkRow> {
  @override
  void didUpdateWidget(StorageBulkRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final started = widget.status == StorageDeleteStatus.deleting &&
        oldWidget.status != StorageDeleteStatus.deleting;
    if (!started) return;
    // Le titre en cours reste en vue. Une ligne que l'on a fait sortir de
    // l'écran n'est plus construite, et ne ramène donc pas la liste à elle.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.findRenderObject()?.showOnScreen(
            duration: AppMotion.move(context),
            curve: AppMotion.curve,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final status = widget.status;
    final reason = widget.reason;
    final done = status == StorageDeleteStatus.done;
    final deleting = status == StorageDeleteStatus.deleting;
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: deleting
            ? AppColors.error.withValues(alpha: 0.1)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (status != null) ...[
            SizedBox(width: 20, height: 20, child: _icon(context, status)),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: TextStyle(
                    color: done
                        ? AppColors.textMuted
                        : AppColors.textPrimary,
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w500,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: AppColors.textMuted,
                    height: 1.35,
                  ),
                ),
                if (reason != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    reason,
                    style: const TextStyle(
                      color: AppColors.warning,
                      fontSize: AppType.subhead,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatBytes(item.size),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.subhead,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      label: [
        item.title,
        formatBytes(item.size),
        if (status != null) storageDeleteStatusLabel(status),
        if (reason != null) reason,
      ].join(', '),
      excludeSemantics: true,
      child: widget.readable ? StorageReadable(radius: 10, child: row) : row,
    );
  }

  Widget _icon(BuildContext context, StorageDeleteStatus status) =>
      switch (status) {
        StorageDeleteStatus.pending => const Icon(Icons.circle_outlined,
            size: 18, color: AppColors.textMuted),
        // Sous « réduire les animations », un sablier à la place de la roue.
        StorageDeleteStatus.deleting => AppMotion.reduced(context)
            ? const Icon(Icons.hourglass_top_rounded,
                size: 18, color: AppColors.error)
            : const Padding(
                padding: EdgeInsets.all(2),
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppColors.error),
              ),
        StorageDeleteStatus.done => const Icon(Icons.check_circle_rounded,
            size: 18, color: AppColors.success),
        StorageDeleteStatus.failed => const Icon(Icons.cancel_rounded,
            size: 18, color: AppColors.warning),
        StorageDeleteStatus.skipped => const Icon(
            Icons.remove_circle_outline_rounded,
            size: 18,
            color: AppColors.textMuted),
      };
}

/// L'état d'un titre, pour qui ne voit pas son icône.
String storageDeleteStatusLabel(StorageDeleteStatus status) => switch (status) {
      StorageDeleteStatus.pending => tr('En attente'),
      StorageDeleteStatus.deleting => tr('Suppression en cours'),
      StorageDeleteStatus.done => tr('Supprimé'),
      StorageDeleteStatus.failed => tr('En échec'),
      StorageDeleteStatus.skipped => tr('Non traité'),
    };
