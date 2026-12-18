import 'package:material_ui/material_ui.dart';

/// La recherche propre à une page, portée par le champ de l'en-tête du
/// bureau au lieu d'un second champ dans la page.
///
/// Sur l'onglet Demandes, deux champs se suivaient : celui de l'en-tête, qui
/// ouvre la recherche de la bibliothèque sous un voile (ADR-0139), et celui
/// du catalogue. L'utilisateur n'en voulait qu'un. La page confie donc au
/// champ de l'en-tête son contrôleur et ses rappels : la frappe y filtre la
/// page en place, sans voile.
class HeaderPageSearch {
  const HeaderPageSearch({
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onSubmitted,
  });

  /// Le texte de la page : le champ de l'en-tête l'affiche et l'édite, et la
  /// page le retrouve tel quel en revenant sur l'onglet.
  final TextEditingController controller;

  final String hint;

  /// Chaque frappe, champ vidé par sa croix compris.
  final ValueChanged<String> onChanged;

  /// Entrée.
  final VoidCallback? onSubmitted;
}

/// Les recherches des pages, par onglet de la coquille (`ShellTabs`).
///
/// Une page l'inscrit tant qu'elle est montée et que l'en-tête du bureau
/// existe ; l'en-tête la prend quand son onglet est affiché et qu'aucune
/// fiche ne le recouvre.
class HeaderPageSearches extends ChangeNotifier {
  HeaderPageSearches._();

  static final HeaderPageSearches instance = HeaderPageSearches._();

  final Map<String, HeaderPageSearch> _byTab = {};

  HeaderPageSearch? of(String tab) => _byTab[tab];

  /// Inscrit la recherche de [tab], ou la retire avec null.
  void set(String tab, HeaderPageSearch? search) {
    if (identical(_byTab[tab], search)) return;
    if (search == null) {
      if (_byTab.remove(tab) == null) return;
    } else {
      _byTab[tab] = search;
    }
    notifyListeners();
  }
}
