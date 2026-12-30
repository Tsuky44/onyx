/// Ce qu'une demande groupée des titres d'une liste fait partir
/// (`POST /api/lists/:id/request`, ADR
/// 2026-12-08-fytroz-demander-une-liste-d-un-coup).
enum WatchListRequestScope {
  /// Chaque titre, même ceux que le serveur a : le compagnon complète ce qui
  /// manque d'une série.
  all,

  /// Seulement ce que le serveur n'a pas (l'onglet « À demander »).
  missing;

  String get wire => switch (this) {
        WatchListRequestScope.all => 'all',
        WatchListRequestScope.missing => 'missing',
      };
}

/// Ce qu'une demande groupée des titres absents d'une saga fait partir
/// (`POST /api/collection/:id/request`, ADR
/// 2026-12-30-fytroz-demander-une-saga-d-un-coup).
enum SagaRequestScope {
  /// Les films de la saga.
  films,

  /// Les films, et ce que l'assistant a ajouté autour.
  all;

  String get wire => switch (this) {
        SagaRequestScope.films => 'films',
        SagaRequestScope.all => 'all',
      };
}

/// L'issue d'un titre, telle que le serveur l'a tranchée.
enum WatchListRequestOutcomeKind {
  requested,
  alreadyRequested,
  available,
  failed;

  /// Une valeur inconnue (un serveur plus récent) se compte en échec : le
  /// récapitulatif ne doit pas annoncer une demande qui n'est pas sûre.
  static WatchListRequestOutcomeKind parse(Object? wire) => switch (wire) {
        'requested' => requested,
        'already_requested' => alreadyRequested,
        'available' => available,
        _ => failed,
      };
}

/// Un titre de la liste, ou de la saga, et ce que la demande en a fait.
class WatchListRequestOutcome {
  const WatchListRequestOutcome({
    required this.itemId,
    required this.title,
    required this.outcome,
    this.tmdbId = 0,
    this.isShow = false,
    this.error,
  });

  factory WatchListRequestOutcome.fromJson(Map<String, dynamic> json) =>
      WatchListRequestOutcome(
        itemId: (json['item_id'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        outcome: WatchListRequestOutcomeKind.parse(json['outcome']),
        tmdbId: (json['tmdb_id'] as num?)?.toInt() ?? 0,
        isShow: json['media_type'] == 'show',
        error: json['error'] as String?,
      );

  final int itemId;
  final String title;
  final WatchListRequestOutcomeKind outcome;
  final int tmdbId;
  final bool isShow;

  /// Pour un échec : pourquoi, tel que le compagnon ou le serveur l'a dit.
  final String? error;
}

/// Le récapitulatif d'une demande groupée : les comptes par issue, puis le
/// détail, dans l'ordre de la liste.
class WatchListRequestResult {
  const WatchListRequestResult({
    required this.requested,
    required this.alreadyRequested,
    required this.available,
    required this.failed,
    required this.items,
  });

  factory WatchListRequestResult.fromJson(Map<String, dynamic> json) =>
      WatchListRequestResult(
        requested: (json['requested'] as num?)?.toInt() ?? 0,
        alreadyRequested: (json['already_requested'] as num?)?.toInt() ?? 0,
        available: (json['available'] as num?)?.toInt() ?? 0,
        failed: (json['failed'] as num?)?.toInt() ?? 0,
        items: [
          for (final raw in json['items'] as List<dynamic>? ?? const [])
            WatchListRequestOutcome.fromJson(
                Map<String, dynamic>.from(raw as Map)),
        ],
      );

  final int requested;
  final int alreadyRequested;
  final int available;
  final int failed;
  final List<WatchListRequestOutcome> items;

  Iterable<WatchListRequestOutcome> get failures =>
      items.where((i) => i.outcome == WatchListRequestOutcomeKind.failed);
}
