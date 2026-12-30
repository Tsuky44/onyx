import 'package:flutter/foundation.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../providers/watch_lists_provider.dart';
import '../../widgets/global/assistant/assistant_wait.dart';
import '../lists/list_section_actions.dart' show listErrorText;

/// Ce que l'assistant ajoute autour d'une saga, sur la page de celle-ci (ADR
/// 2026-12-30-fytroz-la-saga-dans-la-recherche).
///
/// Une demande sans phrase : la saga suffit à la poser. Le serveur garde la
/// réponse, [groups] arrive donc déjà rempli quand quelqu'un l'a demandée.
class SagaAssistant extends ChangeNotifier {
  SagaAssistant({required this.collectionId, required this.provider});

  final int collectionId;
  final WatchListsProvider provider;

  /// Le service sans clé espace ses réponses : la demande part seule au bout
  /// du décompte, comme dans une liste.
  late final AssistantWait wait = AssistantWait(onDue: (_) => complete())
    ..addListener(_notify);

  List<CollectionGroup> _groups = const [];
  bool _supported = false;
  bool _busy = false;
  bool _foundNothing = false;
  String? _error;
  bool _disposed = false;

  List<CollectionGroup> get groups => _groups;

  /// La réponse est attendue.
  bool get busy => _busy;

  /// L'assistant a répondu, et n'a rien à ajouter à cette saga.
  bool get foundNothing => _foundNothing;

  /// Pourquoi la dernière demande est restée sans réponse.
  String? get error => _error;

  /// Le bouton se montre : un assistant ouvert au compte, et un serveur qui
  /// sait compléter une saga.
  bool get isOpen => _supported && provider.assistant.available;

  /// Ce que la page a reçu avec la saga ; demande au passage si le serveur
  /// sait la compléter.
  Future<void> start(List<CollectionGroup> groups) async {
    _groups = groups;
    try {
      _supported = await provider.apiClient.supportsCollections();
    } catch (error) {
      debugPrint('SagaAssistant: capabilities unavailable: $error');
      return;
    }
    _notify();
  }

  /// Demande à l'assistant ce qui entoure la saga.
  Future<void> complete() async {
    if (_busy || wait.active) return;
    _busy = true;
    _error = null;
    _foundNothing = false;
    _notify();
    try {
      final answer = await provider.apiClient.completeCollection(collectionId);
      if (_disposed) return;
      _groups = answer.groups;
      _foundNothing = answer.groups.isEmpty;
      provider.noteAssistantRemaining(answer.remaining);
    } catch (error) {
      debugPrint('SagaAssistant: no answer: $error');
      if (_disposed) return;
      final retryAfter = assistantRetryAfter(error);
      if (retryAfter != null) {
        // Le décompte n'envoie rien d'un texte vide ; celui-ci ne part pas.
        wait.start('saga', retryAfter);
      } else {
        _error = listErrorText(error,
            tr('L’assistant n’a pas répondu. Réessayez dans un instant.'));
      }
    } finally {
      _busy = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    wait.dispose();
    super.dispose();
  }
}
