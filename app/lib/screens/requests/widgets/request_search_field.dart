import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_deferred_keyboard.dart';

/// Le champ de recherche de l'onglet Demandes : une pilule basse, qui ne
/// mange que 40 px de hauteur. Le catalogue et « Mes demandes » ont le même,
/// chacun avec son texte et sa question ([hint]).
class RequestSearchField extends StatelessWidget {
  const RequestSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;

  /// À chaque frappe, et quand la croix vide le champ.
  final VoidCallback onChanged;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: const BorderSide(color: AppColors.border),
    );
    return TvDeferredKeyboard(
      builder: (context, focusNode, canRequestFocus) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => TextField(
          controller: controller,
          focusNode: focusNode,
          canRequestFocus: canRequestFocus,
          onChanged: (_) => onChanged(),
          onSubmitted: (_) => onSubmitted?.call(),
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: AppType.body),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AppColors.surface,
            hintText: hint,
            contentPadding: const EdgeInsets.symmetric(vertical: 11),
            prefixIcon: const Icon(AppIcons.search, size: 18),
            prefixIconConstraints:
                const BoxConstraints(minWidth: 44, minHeight: 40),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      controller.clear();
                      onChanged();
                      onSubmitted?.call();
                    },
                    tooltip: tr('Effacer'),
                    iconSize: 16,
                    icon: const Icon(AppIcons.close),
                  ),
            suffixIconConstraints:
                const BoxConstraints(minWidth: 40, minHeight: 40),
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide:
                  const BorderSide(color: AppColors.primary, width: 1.5),
            ),
          ),
        ),
      ),
    );
  }
}
