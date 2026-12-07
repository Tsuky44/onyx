import 'package:material_ui/material_ui.dart';

/// La recherche tapée dans l'en-tête du bureau.
///
/// L'en-tête reste au-dessus de la feuille de résultats, qui lit [query] ici
/// pour suivre la frappe (`DesktopSearchSheet`, ADR-0139).
class SearchProvider extends ChangeNotifier {
  String _query = '';
  bool _expanded = false;

  bool _assistant = false;

  String get query => _query;

  /// La barre parle à l'assistant au lieu de filtrer les titres (ADR
  /// 2026-12-07-fytroz-la-recherche-a-un-mode-assistant) : la feuille montre
  /// alors la conversation à la place des résultats.
  bool get isAssistant => _assistant;

  void setAssistant(bool value) {
    if (_assistant == value) return;
    _assistant = value;
    notifyListeners();
  }

  bool get isExpanded => _expanded;
  bool get isActive => _query.trim().isNotEmpty;

  void setQuery(String value) {
    if (_query == value) return;
    _query = value;
    notifyListeners();
  }

  void setExpanded(bool value) {
    if (_expanded == value) return;
    _expanded = value;
    notifyListeners();
  }

  void clear() {
    _query = '';
    _expanded = false;
    _assistant = false;
    notifyListeners();
  }
}
