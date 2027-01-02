import 'package:material_ui/material_ui.dart';

import 'storage_browser.dart';

/// Ramène une liste à son début quand elle répond à une autre question : un
/// tri, un filtre ou un type de plus n'a pas à s'ouvrir sur sa soixantième
/// ligne. Une suppression ou une relecture la laisse où elle est.
class StorageScrollReset {
  StorageScrollReset(this.browser, this.scroll) : _question = browser.question {
    browser.addListener(_check);
  }

  final StorageBrowser browser;
  final ScrollController scroll;
  Object _question;

  void _check() {
    final question = browser.question;
    if (question == _question) return;
    _question = question;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void dispose() => browser.removeListener(_check);
}
