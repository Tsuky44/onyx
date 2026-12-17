import 'list_assistant.dart';

/// Le classement des services de l'assistant (ADR
/// 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services) : chaque
/// demande part chez le mieux classé qui ne se repose pas, et le suivant
/// prend le relais quand il est à son quota.

/// Un service tel que réglé sur le serveur. La clé n'en fait jamais partie :
/// seulement le fait qu'elle est là, et ses derniers caractères.
class ListAssistantService {
  const ListAssistantService({
    required this.provider,
    this.enabled = true,
    this.apiKeySet = false,
    this.apiKeyHint,
    this.model = '',
  });

  factory ListAssistantService.fromJson(Map<String, dynamic> json) =>
      ListAssistantService(
        provider: ListAssistantProvider.parse(json['provider'] as String?),
        enabled: json['enabled'] as bool? ?? true,
        apiKeySet: json['api_key_set'] as bool? ?? false,
        apiKeyHint: json['api_key_hint'] as String?,
        model: json['model'] as String? ?? '',
      );

  final ListAssistantProvider provider;
  final bool enabled;
  final bool apiKeySet;
  final String? apiKeyHint;
  final String model;

  /// Vrai quand il ne manque rien pour répondre : rien chez un service sans
  /// clé, une clé et un modèle chez les autres.
  bool get configured => provider.keyless || (apiKeySet && model.isNotEmpty);

  ListAssistantService copyWith({bool? enabled}) => ListAssistantService(
        provider: provider,
        enabled: enabled ?? this.enabled,
        apiKeySet: apiKeySet,
        apiKeyHint: apiKeyHint,
        model: model,
      );

  /// Le classement conseillé (`listassistant.DefaultOrder`), pour un serveur
  /// d'avant le classement qui ne le rend pas.
  static const defaultOrder = [
    ListAssistantProvider.groq,
    ListAssistantProvider.gemini,
    ListAssistantProvider.openRouter,
    ListAssistantProvider.pollinations,
  ];

  /// Lit `list_assistant_services`. Un serveur d'avant le classement n'a que
  /// son service réglé : il est rendu en tête, les autres suivent sans clé.
  static List<ListAssistantService> listFromSettings(
      Map<String, dynamic> json) {
    final raw = json['list_assistant_services'];
    if (raw is List) {
      final seen = <ListAssistantProvider>{};
      return [
        for (final s in raw)
          if (s is Map)
            ListAssistantService.fromJson(Map<String, dynamic>.from(s)),
      ].where((s) => seen.add(s.provider)).toList();
    }
    final legacy =
        ListAssistantProvider.parse(json['list_assistant_provider'] as String?);
    return [
      ListAssistantService(
        provider: legacy,
        apiKeySet: json['list_assistant_api_key_set'] as bool? ?? false,
        apiKeyHint: json['list_assistant_api_key_hint'] as String?,
        model: json['list_assistant_model'] as String? ?? '',
      ),
      for (final p in defaultOrder)
        if (p != legacy) ListAssistantService(provider: p),
    ];
  }
}

/// Ce qu'un enregistrement change à un service. Absent : il garde sa valeur.
/// Le rang du service est sa place dans la liste envoyée.
class ListAssistantServiceUpdate {
  const ListAssistantServiceUpdate({
    required this.provider,
    this.enabled,
    this.apiKey,
    this.clearApiKey = false,
    this.model,
  });

  final ListAssistantProvider provider;
  final bool? enabled;
  final String? apiKey;
  final bool clearApiKey;
  final String? model;

  Map<String, dynamic> toJson() => {
        'provider': provider.wire,
        if (enabled != null) 'enabled': enabled,
        if (apiKey != null && apiKey!.isNotEmpty) 'api_key': apiKey,
        if (clearApiKey) 'clear_api_key': true,
        if (model != null) 'model': model,
      };
}

/// Où en est un service, d'après le serveur.
enum ListAssistantServiceState {
  /// Il répondrait à la prochaine demande.
  active,
  ready,
  resting,
  noKey,
  disabled;

  static ListAssistantServiceState parse(String? wire) => switch (wire) {
        'active' => ListAssistantServiceState.active,
        'ready' => ListAssistantServiceState.ready,
        'resting' => ListAssistantServiceState.resting,
        'disabled' => ListAssistantServiceState.disabled,
        _ => ListAssistantServiceState.noKey,
      };
}

/// Pourquoi un service se repose (`listassistant.Rest*`).
enum ListAssistantRestReason {
  quota,

  /// Le service espace lui-même ses réponses (Pollinations).
  spacing,
  refused,
  model,

  /// Il n'a pas répondu dans le délai.
  timeout,

  /// Il répond par une erreur de son côté (5xx).
  down,
  unreachable;

  static ListAssistantRestReason parse(String? wire) => switch (wire) {
        'quota' => ListAssistantRestReason.quota,
        'spacing' => ListAssistantRestReason.spacing,
        'refused' => ListAssistantRestReason.refused,
        'model' => ListAssistantRestReason.model,
        'timeout' => ListAssistantRestReason.timeout,
        'down' => ListAssistantRestReason.down,
        _ => ListAssistantRestReason.unreachable,
      };
}

/// La cause d'un échec d'un service (`listassistant.Cause*`, ADR
/// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause).
enum ListAssistantFailureCause {
  noKey,
  invalidKey,
  needsKey,
  quota,
  model,
  timeout,
  network,
  down,
  rejected,
  badAnswer,
  unknown;

  static ListAssistantFailureCause? parse(String? wire) => switch (wire) {
        null || '' => null,
        'no_key' => ListAssistantFailureCause.noKey,
        'invalid_key' => ListAssistantFailureCause.invalidKey,
        'needs_key' => ListAssistantFailureCause.needsKey,
        'quota' => ListAssistantFailureCause.quota,
        'model' => ListAssistantFailureCause.model,
        'timeout' => ListAssistantFailureCause.timeout,
        'network' => ListAssistantFailureCause.network,
        'down' => ListAssistantFailureCause.down,
        'rejected' => ListAssistantFailureCause.rejected,
        'bad_answer' => ListAssistantFailureCause.badAnswer,
        _ => ListAssistantFailureCause.unknown,
      };
}

class ListAssistantServiceStatus {
  const ListAssistantServiceStatus({
    required this.provider,
    required this.state,
    this.reason,
    this.retryAfter = Duration.zero,
    this.requestsToday = 0,
    this.answersTotal = 0,
    this.models = const [],
    this.lastAnswerAt,
    this.lastError,
    this.lastErrorDetail = '',
    this.lastErrorAt,
  });

  factory ListAssistantServiceStatus.fromJson(Map<String, dynamic> json) {
    final state = ListAssistantServiceState.parse(json['state'] as String?);
    final last = json['last_answer_at'] as String?;
    final failedAt = json['last_error_at'] as String?;
    return ListAssistantServiceStatus(
      provider: ListAssistantProvider.parse(json['provider'] as String?),
      state: state,
      reason: state == ListAssistantServiceState.resting
          ? ListAssistantRestReason.parse(json['reason'] as String?)
          : null,
      retryAfter: Duration(
          seconds: (json['retry_after_seconds'] as num?)?.toInt() ?? 0),
      requestsToday: (json['requests_today'] as num?)?.toInt() ?? 0,
      answersTotal: (json['answers_total'] as num?)?.toInt() ?? 0,
      models: [
        for (final m in json['models'] as List<dynamic>? ?? const [])
          if (m is Map)
            ListAssistantModelUsage.fromJson(Map<String, dynamic>.from(m)),
      ],
      lastAnswerAt:
          last == null || last.isEmpty ? null : DateTime.tryParse(last),
      lastError:
          ListAssistantFailureCause.parse(json['last_error'] as String?),
      lastErrorDetail: json['last_error_detail'] as String? ?? '',
      lastErrorAt: failedAt == null || failedAt.isEmpty
          ? null
          : DateTime.tryParse(failedAt),
    );
  }

  final ListAssistantProvider provider;
  final ListAssistantServiceState state;

  /// Seulement quand [state] vaut [ListAssistantServiceState.resting].
  final ListAssistantRestReason? reason;
  final Duration retryAfter;
  /// Les demandes parties chez lui aujourd'hui, refus compris : ce que son
  /// quota compte.
  final int requestsToday;

  /// Ses réponses depuis toujours, tous modèles confondus.
  final int answersTotal;

  /// Le détail de [answersTotal], du modèle le plus utilisé au moins utilisé.
  final List<ListAssistantModelUsage> models;
  final DateTime? lastAnswerAt;

  /// La cause de son dernier échec depuis sa dernière réponse ; null s'il
  /// n'a pas échoué depuis. [lastErrorDetail] : le code HTTP et le message du
  /// fournisseur.
  final ListAssistantFailureCause? lastError;
  final String lastErrorDetail;
  final DateTime? lastErrorAt;
}

/// Le total des réponses d'un modèle d'un service.
class ListAssistantModelUsage {
  const ListAssistantModelUsage({required this.model, required this.answers});

  factory ListAssistantModelUsage.fromJson(Map<String, dynamic> json) =>
      ListAssistantModelUsage(
        model: json['model'] as String? ?? '',
        answers: (json['answers'] as num?)?.toInt() ?? 0,
      );

  final String model;
  final int answers;
}

/// `GET /api/settings/list-assistant/status` : l'état en direct des services,
/// dans l'ordre du classement.
class ListAssistantStatus {
  const ListAssistantStatus({
    this.enabled = false,
    this.active,
    this.services = const [],
  });

  factory ListAssistantStatus.fromJson(Map<String, dynamic> json) {
    final active = json['active'] as String?;
    return ListAssistantStatus(
      enabled: json['enabled'] as bool? ?? false,
      active: active == null || active.isEmpty
          ? null
          : ListAssistantProvider.parse(active),
      services: [
        for (final s in json['services'] as List<dynamic>? ?? const [])
          if (s is Map)
            ListAssistantServiceStatus.fromJson(Map<String, dynamic>.from(s)),
      ],
    );
  }

  final bool enabled;

  /// Le service qui répondrait à la prochaine demande ; null s'il n'y en a
  /// aucun.
  final ListAssistantProvider? active;
  final List<ListAssistantServiceStatus> services;

  ListAssistantServiceStatus? of(ListAssistantProvider provider) {
    for (final s in services) {
      if (s.provider == provider) return s;
    }
    return null;
  }
}
