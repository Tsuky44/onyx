import 'package:flutter/foundation.dart';

import '../../models/models.dart';
import '../../models/media_request.dart';
import '../../models/my_request.dart';
import '../../services/api_client.dart';

/// Demander d'un coup les titres d'une saga que le serveur n'a pas (ADR
/// 2026-12-30-fytroz-demander-une-saga-d-un-coup).
class SagaRequest extends ChangeNotifier {
  SagaRequest({required this.collectionId, required this.api});

  final int collectionId;
  final ApiClient api;

  bool _supported = false;
  bool _busy = false;
  bool _disposed = false;

  /// Ce que la page a déjà demandé : série ou film, et numéro TMDB.
  final Set<(bool, int)> _asked = {};

  /// Le serveur actif connaît la route.
  bool get supported => _supported;

  /// Les demandes sont en train de partir.
  bool get busy => _busy;

  Future<void> start() async {
    try {
      _supported = await api.supportsCollectionRequest();
    } catch (error) {
      debugPrint('SagaRequest: capabilities unavailable: $error');
      return;
    }
    _notify();
  }

  /// Le titre est en route : demandé d'ici, ou dans [mine], les demandes du
  /// compte.
  bool isAsked(CatalogItem title, List<MyRequest> mine) {
    if (title.isOwned) return false;
    final isShow = title.mediaType == MediaType.show;
    return _asked.contains((isShow, title.tmdbId)) ||
        mine.any((request) =>
            request.isInFlight &&
            request.tmdbId == title.tmdbId &&
            (request.mediaType == RequestMediaType.tv) == isShow);
  }

  Future<WatchListRequestResult> send(SagaRequestScope scope) async {
    _busy = true;
    _notify();
    try {
      final result = await api.requestCollection(collectionId, scope);
      for (final title in result.items) {
        if (title.outcome == WatchListRequestOutcomeKind.requested ||
            title.outcome == WatchListRequestOutcomeKind.alreadyRequested) {
          _asked.add((title.isShow, title.tmdbId));
        }
      }
      return result;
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
    super.dispose();
  }
}
