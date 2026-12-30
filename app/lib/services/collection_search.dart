import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../utils/search_match.dart';
import 'api_client.dart';

/// Les sagas de la recherche en cours, pour les poser au-dessus de ses
/// résultats (ADR 2026-12-30-fytroz-la-saga-dans-la-recherche).
///
/// Comme `UnavailableTitlesSearch`, la requête part à la pause dans la frappe,
/// et la réponse à une recherche déjà quittée est jetée. Elle part pour tous
/// les comptes : une saga dont le serveur a les films ne se demande pas.
class CollectionSearch extends ChangeNotifier {
  CollectionSearch(
    this._api, {
    this.debounce = const Duration(milliseconds: 350),
  });

  final ApiClient _api;
  final Duration debounce;

  /// Le serveur ne répond rien à une lettre seule.
  static const int minLength = 2;

  String _query = '';
  String _answered = '';
  List<CollectionMatch> _answer = const [];
  Timer? _pause;
  int _generation = 0;
  bool _supported = false;
  bool _disposed = false;

  /// Cherche [query]. Ne prévient personne sur le coup, et peut donc s'appeler
  /// pendant une construction.
  void search(String query) {
    final wanted = query.trim();
    if (wanted == _query) return;
    _query = wanted;
    final generation = ++_generation;
    _pause?.cancel();
    _pause = null;
    if (wanted.length < minLength || wanted == _answered) return;
    _pause = Timer(debounce, () => _ask(wanted, generation));
  }

  /// Les sagas de [query]. En attendant sa réponse, celles de la précédente
  /// restent si leur nom y répond encore : la carte ne clignote pas à chaque
  /// lettre.
  List<CollectionMatch> resultsFor(String query) {
    final shown = query.trim();
    if (shown.length < minLength) return const [];
    if (shown == _answered) return _answer;
    return [
      for (final match in _answer)
        if (searchMatchRank(match.info.name, shown) != null) match,
    ];
  }

  Future<void> _ask(String query, int generation) async {
    final List<CollectionMatch> found;
    try {
      _supported = _supported || await _api.supportsCollections();
      if (!_supported) return;
      found = await _api.searchCollections(query);
    } catch (error) {
      // Sans saga, la recherche garde ses films : rien à dire à l'écran.
      debugPrint('CollectionSearch: no answer: $error');
      return;
    }
    if (_disposed || generation != _generation) return;
    _answered = query;
    _answer = found;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pause?.cancel();
    super.dispose();
  }
}
