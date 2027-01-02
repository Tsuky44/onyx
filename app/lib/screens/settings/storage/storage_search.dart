import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import 'storage_browser.dart';

/// La recherche par titre.
class StorageSearchField extends StatelessWidget {
  const StorageSearchField({
    super.key,
    required this.browser,
    required this.controller,
    this.dense = false,
  });

  final StorageBrowser browser;
  final TextEditingController controller;

  /// Le champ plein et sans filet des écrans en fiche et liste, à la hauteur
  /// de leurs puces.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return TvDeferredKeyboard(
      builder: (context, focusNode, canRequestFocus) => TextField(
        focusNode: focusNode,
        canRequestFocus: canRequestFocus,
        controller: controller,
        onChanged: browser.search,
        textInputAction: TextInputAction.search,
        style: dense ? const TextStyle(fontSize: AppType.subhead) : null,
        decoration: InputDecoration(
          hintText: dense ? tr('Chercher un titre') : tr('Rechercher un titre…'),
          isDense: true,
          filled: dense ? true : null,
          fillColor: dense ? AppColors.surface : null,
          contentPadding: dense ? const EdgeInsets.symmetric(vertical: 9) : null,
          border: dense ? _border(Colors.transparent) : null,
          enabledBorder: dense ? _border(Colors.transparent) : null,
          focusedBorder: dense ? _border(AppColors.textSecondary) : null,
          prefixIcon: Icon(AppIcons.search, size: dense ? 15 : 20),
          prefixIconConstraints:
              dense ? const BoxConstraints(minWidth: 36, minHeight: 36) : null,
          suffixIconConstraints:
              dense ? const BoxConstraints(minWidth: 34, minHeight: 36) : null,
          suffixIcon: browser.searchText.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('Effacer la recherche'),
                  padding: dense ? EdgeInsets.zero : null,
                  icon: const Icon(AppIcons.close, size: 18),
                  onPressed: () {
                    controller.clear();
                    browser.search('');
                  },
                ),
        ),
      ),
    );
  }
}

OutlineInputBorder _border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: color),
    );

/// « Actualiser » : relit la liste du serveur.
class StorageRefreshButton extends StatelessWidget {
  const StorageRefreshButton({super.key, required this.browser});

  final StorageBrowser browser;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tr('Actualiser'),
      onPressed: browser.loading ? null : browser.load,
      icon: browser.loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(AppIcons.refresh, size: 20),
    );
  }
}
