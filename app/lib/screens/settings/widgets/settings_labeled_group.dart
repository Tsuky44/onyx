import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import 'settings_ui.dart';

/// Un groupe de lignes dont le titre est posé au-dessus de la carte et la note
/// en dessous, pour les pages d'un téléphone qui enchaînent plusieurs petites
/// cartes : la carte ne contient que ce qu'on touche.
///
/// [SettingsGroup] garde son en-tête dans la carte, pour les pages larges où
/// les cartes sont côte à côte.
class SettingsLabeledGroup extends StatelessWidget {
  const SettingsLabeledGroup({
    super.key,
    this.label,
    this.footer,
    this.dividerIndent = 16,
    required this.children,
  });

  final String? label;
  final String? footer;

  /// Le retrait du filet entre deux lignes, pour qu'il parte du texte et non
  /// de l'icône.
  final double dividerIndent;
  final List<Widget> children;

  static const _note = TextStyle(
    color: AppColors.textSecondary,
    fontSize: AppType.subhead,
    height: 1.4,
  );

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    final footer = this.footer;
    return Padding(
      padding: const EdgeInsets.only(bottom: kSettingsCardGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Semantics(
                header: true,
                child: Text(
                  label,
                  style: _note.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: dividerIndent,
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  children[i],
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(footer, style: _note),
            ),
        ],
      ),
    );
  }
}
