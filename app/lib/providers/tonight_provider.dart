import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/media.dart';
import '../models/tonight_answer.dart';
import '../models/tonight_idea.dart';
import '../services/api_client.dart';

/// « Des idées pour ce soir » du compte connecté (ADR
/// 2026-12-25-fytroz-une-idee-pour-ce-soir).
///
/// Le serveur choisit les titres et s'en souvient : ce provider le relit et lui
/// transmet « Autre idée » et « Déjà vu ». Un serveur qui ne connaît pas l'idée
/// du soir laisse [ideas] vide : rien ne s'affiche.
class TonightProvider extends ChangeNotifier {
  TonightProvider(this.apiClient);

  final ApiClient apiClient;

  TonightAnswer _answer = const TonightAnswer();
  bool _busy = false;
  int _request = 0;
  bool _disposed = false;

  /// Au plus trois, dans l'ordre du serveur.
  List<TonightIdea> get ideas => _answer.ideas;

  /// Qui les a coupées ; nul quand elles sont là.
  TonightOff? get off => _answer.off;

  /// Le compte peut les couper : un serveur d'avant ne le sait pas.
  bool get canTurnOff => _answer.canTurnOff;

  /// Un geste attend la réponse du serveur. Les boutons restent actifs : en
  /// désactiver un qui a le focus le ferait perdre à la télécommande.
  bool get busy => _busy;

  /// Le temps qu'une recherche dure au moins. Le serveur répond souvent en
  /// quelques centièmes : le titre changeait sans qu'on voie que son geste
  /// avait compté.
  static const Duration _shownFor = Duration(milliseconds: 600);

  /// Relit les idées. Un échec garde celles qu'on avait : une coupure réseau ne
  /// doit pas faire sauter l'accueil.
  Future<void> load() async {
    if (_busy) return;
    final request = ++_request;
    try {
      final fresh = await apiClient.getTonight();
      if (_disposed || request != _request) return;
      _answer = fresh;
      notifyListeners();
    } catch (e) {
      debugPrint('TonightProvider: idée du soir indisponible: $e');
    }
  }

  /// Coupe ou remet les idées du compte. Lève quand le serveur refuse ou ne
  /// répond pas : rien n'a alors changé.
  Future<void> setEnabled(bool enabled) async {
    final request = ++_request;
    // Une recherche en cours rendrait une réponse d'avant ce choix : la
    // génération l'écarte, et elle ne remettra donc pas [busy] à zéro.
    _busy = false;
    final fresh = await apiClient.setMyTonight(enabled);
    if (_disposed || request != _request) return;
    _answer = fresh;
    notifyListeners();
  }

  /// « Autre idée », à la place de [idea]. Faux quand le serveur n'en a plus ;
  /// lève quand il ne répond pas, et les idées affichées restent.
  Future<bool> next(TonightIdea idea) =>
      _replace(() => apiClient.nextTonight(idea.media.id));

  /// « Déjà vu » : le titre rejoint l'historique, et le serveur en propose un
  /// autre. Rend et lève comme [next].
  Future<bool> markSeen(TonightIdea idea) => _replace(() async {
        // Une série, c'est tous ses épisodes : le serveur les connaît. Un film
        // passe par la route de toujours, qu'un serveur d'avant a aussi.
        if (idea.media.type == MediaType.show) {
          return apiClient.nextTonight(idea.media.id, seen: true);
        }
        await apiClient.setMediaWatched(idea.media.id, true);
        return apiClient.getTonight();
      });

  Future<bool> _replace(Future<TonightAnswer> Function() ask) async {
    if (_busy) return true;
    final before = ideas.length;
    final request = ++_request;
    _busy = true;
    notifyListeners();
    final shown = Stopwatch()..start();
    try {
      final fresh = await ask();
      final left = _shownFor - shown.elapsed;
      if (left > Duration.zero) await Future<void>.delayed(left);
      if (_disposed || request != _request) return true;
      _answer = fresh;
      return fresh.ideas.length >= before;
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
    _answer = const TonightAnswer();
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
