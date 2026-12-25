import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/tonight_idea.dart';
import '../services/api_client.dart';

/// « Une idée pour ce soir » du compte connecté (ADR
/// 2026-12-25-fytroz-une-idee-pour-ce-soir).
///
/// Le serveur choisit le film et s'en souvient : ce provider le relit et lui
/// transmet « Autre idée » et « Déjà vu ». Un serveur qui ne connaît pas l'idée
/// du soir laisse [idea] nulle : rien ne s'affiche.
class TonightProvider extends ChangeNotifier {
  TonightProvider(this.apiClient);

  final ApiClient apiClient;

  TonightIdea? _idea;
  bool _busy = false;
  int _request = 0;
  bool _disposed = false;

  TonightIdea? get idea => _idea;

  /// Un geste attend la réponse du serveur. Les boutons restent actifs : en
  /// désactiver un qui a le focus le ferait perdre à la télécommande.
  bool get busy => _busy;

  /// Relit l'idée. Un échec garde celle qu'on avait : une coupure réseau ne
  /// doit pas faire sauter l'accueil.
  Future<void> load() async {
    if (_busy) return;
    final request = ++_request;
    try {
      final fresh = await apiClient.getTonight();
      if (_disposed || request != _request) return;
      _idea = fresh;
      notifyListeners();
    } catch (e) {
      debugPrint('TonightProvider: idée du soir indisponible: $e');
    }
  }

  /// « Autre idée ». Faux quand il n'y en a plus ; lève quand le serveur ne
  /// répond pas, et l'idée affichée reste.
  Future<bool> next() => _replace((id) => apiClient.nextTonight(id));

  /// « Déjà vu » : le film rejoint l'historique, et le serveur en propose un
  /// autre. Rend et lève comme [next].
  Future<bool> markSeen() => _replace((id) async {
        await apiClient.setMediaWatched(id, true);
        return apiClient.getTonight();
      });

  Future<bool> _replace(Future<TonightIdea?> Function(int mediaId) ask) async {
    final current = _idea;
    if (current == null || _busy) return true;
    final request = ++_request;
    _busy = true;
    notifyListeners();
    try {
      final fresh = await ask(current.media.id);
      if (_disposed || request != _request) return true;
      _idea = fresh;
      return fresh != null;
    } finally {
      // Un changement de serveur en cours de route a déjà tout remis à zéro.
      if (!_disposed && request == _request) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  /// Vide l'état du serveur qu'on quitte. Voir `LibraryProvider.reset`.
  void reset() {
    _request++;
    _idea = null;
    _busy = false;
    notifyListeners();
    unawaited(load());
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
