import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_icons.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import 'storage_browser.dart';

/// La recherche par titre.
class StorageSearchField extends StatelessWidget {
  const StorageSearchField({
    super.key,
    required this.browser,
    required this.controller,
  });

  final StorageBrowser browser;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return TvDeferredKeyboard(
      builder: (context, focusNode, canRequestFocus) => TextField(
        focusNode: focusNode,
        canRequestFocus: canRequestFocus,
        controller: controller,
        onChanged: browser.search,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: tr('Rechercher un titre…'),
          isDense: true,
          prefixIcon: const Icon(AppIcons.search, size: 20),
          suffixIcon: browser.searchText.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('Effacer la recherche'),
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
