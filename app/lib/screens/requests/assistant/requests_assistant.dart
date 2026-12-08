import 'package:material_ui/material_ui.dart';

import '../../../models/models.dart';
import '../../../models/watch_list.dart';
import '../../../navigation/detail_flight.dart';
import '../request_detail_launch.dart';

/// Ce que fait un titre recommandé quand on l'ouvre (ADR
/// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder). L'assistant ne vit
/// plus que dans la recherche : l'onglet Demandes n'a plus son bouton (ADR
/// 2026-12-08-fytroz-l-assistant-quitte-les-demandes).
abstract final class RequestsAssistant {
  /// Ouvre un titre recommandé : sa fiche s'il est sur le serveur, sa fiche
  /// de demande sinon. L'assistant ne demande rien lui-même.
  static Future<void> open(BuildContext rowContext, ListAssistantTitle title) {
    if (!title.isOnServer) {
      return openRequestDetail(rowContext, title.toRequestItem(),
          measureCard: false);
    }
    return openMediaDetail(
      rowContext,
      Media(
        id: title.mediaId,
        type: title.mediaType == WatchListMediaType.show
            ? MediaType.show
            : MediaType.movie,
        title: title.title,
        duration: 0,
        tmdbId: title.tmdbId,
        releaseDate: title.releaseDate,
        createdAt: DateTime.now(),
      ),
      measureCard: false,
    );
  }
}
