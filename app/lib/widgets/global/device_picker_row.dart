import 'package:material_ui/material_ui.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_type.dart';

/// Une ligne du sélecteur d'appareil, la même pour « Piloter un appareil »
/// et « Lire sur… » : une tuile d'icône, le nom, ce que fait l'appareil, la
/// progression de ce qu'il lit, et à droite un badge ou une action.
///
/// Choisie, la ligne se cerne d'accent. Sans [onTap], elle se lit sans se
/// toucher (appareil hors ligne, « En lecture ici »).
class DevicePickerRow extends StatelessWidget {
  const DevicePickerRow({
    super.key,
    required this.icon,
    required this.name,
    required this.status,
    this.warning = false,
    this.progress,
    this.selected = false,
    this.busy = false,
    this.trailing,
    this.onTap,
    this.below,
  });

  final IconData icon;
  final String name;
  final String status;

  /// Le statut dit une gêne (quelqu'un d'autre s'en sert) : il passe en
  /// orange.
  final bool warning;

  /// De 0 à 1 : où en est ce que l'appareil lit. Nul, pas de barre.
  final double? progress;
  final bool selected;

  /// Une connexion ou un envoi en cours : un rond tourne à la place de
  /// [trailing].
  final bool busy;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Ce qui se déplie sous la ligne, dans son cadre : la question avant de
  /// remplacer une lecture.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final dim = !enabled && !selected;
    final tile = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.surfaceHover,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon,
          size: 22, color: selected ? AppColors.accent : AppColors.textPrimary),
    );
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: AppType.callout, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: AppType.subhead,
                color: warning ? AppColors.warning : AppColors.textSecondary)),
        if (progress != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 3,
                backgroundColor: AppColors.border,
                color: AppColors.textSecondary,
              ),
            ),
          ),
      ],
    );
    final end = busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          )
        : trailing;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      child: Row(
        children: [
          tile,
          const SizedBox(width: 14),
          Expanded(child: texts),
          if (end != null) ...[const SizedBox(width: 8), end],
        ],
      ),
    );
    return Opacity(
      opacity: dim ? 0.5 : 1,
      child: Container(
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.10)
              : Colors.transparent,
          border: Border.all(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.55)
                : Colors.transparent,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              selected: selected,
              button: enabled,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(16),
                child: row,
              ),
            ),
            if (below != null) below!,
          ],
        ),
      ),
    );
  }
}

/// Le badge d'une ligne choisie : « Piloté ».
class DevicePickerBadge extends StatelessWidget {
  const DevicePickerBadge(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label,
          style: const TextStyle(
              fontSize: AppType.footnote,
              fontWeight: FontWeight.w700,
              color: AppColors.accent)),
    );
  }
}

/// Le titre d'une section : « CET APPAREIL », « ONYX OUVERT · 3 ».
class DevicePickerSection extends StatelessWidget {
  const DevicePickerSection(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Semantics(
        header: true,
        child: Text(label.toUpperCase(),
            style: const TextStyle(
                fontSize: AppType.caption,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
                // textMuted passerait sous 4,5:1 sur le fond de la feuille.
                color: AppColors.textSecondary)),
      ),
    );
  }
}
