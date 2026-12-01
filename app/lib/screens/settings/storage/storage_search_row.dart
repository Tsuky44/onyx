import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_icons.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import 'storage_browser.dart';

/// La recherche par titre et « Actualiser ».
class StorageSearchRow extends StatelessWidget {
  const StorageSearchRow({
    super.key,
    required this.browser,
    required this.controller,
  });

  final StorageBrowser browser;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: TvDeferredKeyboard(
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
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: tr('Actualiser'),
          onPressed: browser.loading ? null : browser.load,
          icon: browser.loading
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(AppIcons.refresh, size: 20),
        ),
      ],
    );
  }
}
