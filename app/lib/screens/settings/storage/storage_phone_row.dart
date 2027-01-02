import 'package:material_ui/material_ui.dart';

import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import 'storage_desk_row.dart' show StorageWatchedMark;
import 'storage_poster.dart';
import 'storage_target.dart';
import 'storage_texts.dart';

/// Une ligne sur un téléphone : l'affiche, le titre, s'il sert encore, et son
/// poids au bout. Une seule cible ; la case n'apparaît qu'une fois la sélection
/// commencée, et toute la ligne coche alors.
class StoragePhoneRow extends StatelessWidget {
  const StoragePhoneRow({
    super.key,
    required this.item,
    required this.selecting,
    required this.checked,
    required this.requestsAvailable,
    required this.onOpen,
    required this.onToggle,
  });

  final StorageItem item;

  /// Au moins un titre est coché.
  final bool selecting;
  final bool checked;
  final bool requestsAvailable;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  /// Une ligne dont chaque texte est rempli, pour la hauteur des autres.
  static Widget prototype() => const ExcludeFocus(
        child: ExcludeSemantics(
          child: StoragePhoneRow(
            item: StorageItem(id: -1, isShow: true, title: 'M', size: 1),
            selecting: false,
            checked: false,
            requestsAvailable: true,
            onOpen: _nothing,
            onToggle: _nothing,
          ),
        ),
      );

  static void _nothing() {}

  @override
  Widget build(BuildContext context) {
    return StorageTarget(
      label: item.title,
      value: storageSpokenRow(item, requests: requestsAvailable),
      button: !selecting,
      checked: selecting ? checked : null,
      onTap: selecting ? onToggle : onOpen,
      onLongPress: onToggle,
      borderRadius: BorderRadius.zero,
      builder: (context, state) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: checked
              ? AppColors.textPrimary.withValues(alpha: 0.06)
              : state.hovered
                  ? AppColors.surface
                  : null,
          border: Border(bottom: BorderSide(color: AppColors.glassBorder)),
        ),
        child: Row(
          children: [
            _check(context),
            StoragePoster(
              url: item.posterUrl,
              isShow: item.isShow,
              width: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.callout,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 2),
                  StorageWatchedMark(
                    item: item,
                    text: item.isPlaying
                        ? storagePlayingText(item)
                        : storageWatchedSentence(item),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatBytes(item.size),
              maxLines: 1,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: AppType.callout,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _check(BuildContext context) {
    final mark = selecting
        ? Padding(
            padding: const EdgeInsets.only(right: 14),
            child: StorageCheckMark(value: checked, plain: true),
          )
        : const SizedBox.shrink();
    // Pas un AnimatedSize à durée nulle (ADR-0092).
    if (AppMotion.reduced(context)) return mark;
    return AnimatedSize(
      duration: AppMotion.move(context, AppMotion.micro),
      curve: AppMotion.curve,
      alignment: Alignment.centerRight,
      child: mark,
    );
  }
}
