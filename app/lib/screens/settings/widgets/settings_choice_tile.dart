import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_mode.dart';
import 'settings_choice_focus.dart';
import 'settings_segmented.dart';
import 'settings_ui.dart' show SettingsIcon;

/// Un choix parmi quelques options : le libellé, et ses segments au bout de la
/// ligne quand ils y tiennent, dessous sinon.
class SettingsChoiceTile<T> extends StatelessWidget {
  const SettingsChoiceTile({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.footnote,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final IconData? icon;
  final String title;
  final String? subtitle;
  final String? footnote;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final tile = _buildTile();
    if (!TvScope.of(context)) return tile;
    return SettingsChoiceFocus(
      selectedIndex: options.indexWhere((option) => option.$1 == value),
      child: tile,
    );
  }

  Widget _buildTile() {
    final segments = SettingsSegmented<T>(
      value: value,
      options: options,
      onChanged: onChanged,
    );
    final needed =
        SettingsSegmented.estimateWidth(options.map((option) => option.$2));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: LayoutBuilder(builder: (context, constraints) {
        // Au bout de la ligne s'il reste au libellé au moins sa moitié.
        final inline = needed <= constraints.maxWidth * 0.5;
        final label = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: AppType.body,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(
                subtitle!,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.footnote,
                  height: 1.35,
                ),
              ),
            ],
          ],
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              SettingsIcon(icon!, size: 30),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (inline)
                    Row(
                      children: [
                        Expanded(child: label),
                        const SizedBox(width: 12),
                        segments,
                      ],
                    )
                  else ...[
                    label,
                    const SizedBox(height: 10),
                    segments,
                  ],
                  if (footnote != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      footnote!,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      }),
    );
  }
}
