import 'list_assistant_services.dart';
import 'media_request.dart';
import 'tmdb_image_url.dart';
import 'watch_list.dart';

/// Ce que le compte peut attendre de l'assistant de liste sur ce serveur
/// (`GET /api/list-assistant`, ADR
/// 2026-12-07-fytroz-un-assistant-compose-une-liste).
class ListAssistantAccess {
  const ListAssistantAccess({
    required this.available,
    this.dailyLimit = 0,
    this.remaining = 0,
  });

  /// Rien à proposer : serveur trop ancien, assistant éteint ou fermé à ce
  /// compte.
  static const none = ListAssistantAccess(available: false);

  factory ListAssistantAccess.fromJson(Map<String, dynamic> json) =>
      ListAssistantAccess(
        available: json['available'] as bool? ?? false,
        dailyLimit: (json['daily_limit'] as num?)?.toInt() ?? 0,
        remaining: (json['remaining'] as num?)?.toInt() ?? 0,
      );

  final bool available;
  final int dailyLimit;

  /// Les demandes qu'il reste au compte aujourd'hui.
  final int remaining;
}

/// Un titre proposé par l'assistant, déjà retrouvé dans le catalogue par le
/// serveur : il n'en propose aucun qu'il n'a pas vérifié.
class ListAssistantTitle {
  const ListAssistantTitle({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    this.releaseDate,
    this.posterPath,
    this.mediaId = 0,
    this.inList = false,
    this.seasonNumber = 0,
    this.replacesSeries = false,
  });

  factory ListAssistantTitle.fromJson(Map<String, dynamic> json) =>
      ListAssistantTitle(
        tmdbId: (json['tmdb_id'] as num?)?.toInt() ?? 0,
        mediaType: WatchListMediaType.parse(json['media_type'] as String?),
        title: json['title'] as String? ?? '',
        releaseDate: json['release_date'] as String?,
        posterPath: json['poster_path'] as String?,
        mediaId: (json['media_id'] as num?)?.toInt() ?? 0,
        inList: json['in_list'] as bool? ?? false,
        seasonNumber: (json['season_number'] as num?)?.toInt() ?? 0,
        replacesSeries: json['replaces_series'] as bool? ?? false,
      );

  /// La proposition est cette saison de la série ; 0, le titre entier.
  final int seasonNumber;

  /// Une saison d'une série que la liste contient entière : l'ajouter peut
  /// retirer la série, que ses saisons remplacent.
  final bool replacesSeries;

  String? get seasonLabel => watchListSeasonLabel(seasonNumber);

  final int tmdbId;
  final WatchListMediaType mediaType;
  final String title;
  final String? releaseDate;
  final String? posterPath;

  /// Le film ou la série du serveur ; 0 quand il ne l'a pas.
  final int mediaId;

  /// Déjà dans la liste : l'ajouter ne changerait rien.
  final bool inList;

  bool get isOnServer => mediaId > 0;

  /// Ce qui distingue ce titre de tous les autres d'une proposition.
  String get key => '${mediaType.wire}:$tmdbId:$seasonNumber';

  String? get year => releaseDate != null && releaseDate!.length >= 4
      ? releaseDate!.substring(0, 4)
      : null;

  String? get posterUrl => tmdbImageUrl(posterPath, 'w185');

  /// L'affiche des grandes cartes de l'assistant plein écran : `w185` y
  /// paraît floue dès 200 points de large.
  String? get largePosterUrl => tmdbImageUrl(posterPath, 'w342');

  ListableTitle toListable() => ListableTitle.proposed(
        title: title,
        mediaType: mediaType,
        mediaId: mediaId,
        tmdbId: tmdbId,
        posterPath: posterPath,
        releaseDate: releaseDate,
        seasonNumber: seasonNumber,
      );

  /// Le même titre, tel que le compagnon de demandes l'attend.
  RequestMediaItem toRequestItem() => RequestMediaItem(
        id: tmdbId,
        mediaType: mediaType == WatchListMediaType.show
            ? RequestMediaType.tv
            : RequestMediaType.movie,
        title: title,
        overview: '',
        posterPath: posterPath,
        backdropPath: null,
        releaseDate: releaseDate,
        rating: 0,
        status: RequestMediaStatus.unknown,
      );
}

class ListAssistantSection {
  const ListAssistantSection({required this.name, required this.titles});

  factory ListAssistantSection.fromJson(Map<String, dynamic> json) =>
      ListAssistantSection(
        name: json['name'] as String? ?? '',
        titles: [
          for (final t in json['titles'] as List<dynamic>? ?? const [])
            ListAssistantTitle.fromJson(Map<String, dynamic>.from(t as Map)),
        ],
      );

  /// Vide pour les titres proposés hors catégorie.
  final String name;
  final List<ListAssistantTitle> titles;
}

/// La réponse de l'assistant à une demande : quelques mots, et une proposition
/// que rien n'a encore écrit dans la liste.
class ListAssistantAnswer {
  const ListAssistantAnswer({
    required this.reply,
    required this.sections,
    required this.context,
    this.unresolved = 0,
    this.remaining = 0,
  });

  factory ListAssistantAnswer.fromJson(Map<String, dynamic> json) =>
      ListAssistantAnswer(
        reply: json['reply'] as String? ?? '',
        sections: [
          for (final s in json['sections'] as List<dynamic>? ?? const [])
            ListAssistantSection.fromJson(Map<String, dynamic>.from(s as Map)),
        ],
        context: json['context'] as String? ?? '',
        unresolved: (json['unresolved'] as num?)?.toInt() ?? 0,
        remaining: (json['remaining'] as num?)?.toInt() ?? 0,
      );

  final String reply;
  final List<ListAssistantSection> sections;

  /// Ce que l'app renvoie comme tour de l'assistant à la demande suivante,
  /// pour qu'il sache ce qu'il avait proposé.
  final String context;

  /// Les titres qu'il a cités et que le catalogue ne connaît pas.
  final int unresolved;
  final int remaining;

  Iterable<ListAssistantTitle> get titles =>
      sections.expand((section) => section.titles);
}

/// Ce que l'assistant recommande de regarder
/// (`POST /api/assistant/recommendations`, ADR
/// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).
class RecommendationAnswer {
  const RecommendationAnswer({
    required this.reply,
    required this.titles,
    required this.context,
    this.serverOnly = false,
    this.notOnServer = 0,
    this.unresolved = 0,
    this.alreadySeen = 0,
    this.remaining = 0,
  });

  factory RecommendationAnswer.fromJson(Map<String, dynamic> json) =>
      RecommendationAnswer(
        reply: json['reply'] as String? ?? '',
        titles: [
          for (final t in json['titles'] as List<dynamic>? ?? const [])
            ListAssistantTitle.fromJson(Map<String, dynamic>.from(t as Map)),
        ],
        context: json['context'] as String? ?? '',
        serverOnly: json['server_only'] as bool? ?? false,
        notOnServer: (json['not_on_server'] as num?)?.toInt() ?? 0,
        unresolved: (json['unresolved'] as num?)?.toInt() ?? 0,
        alreadySeen: (json['already_seen'] as num?)?.toInt() ?? 0,
        remaining: (json['remaining'] as num?)?.toInt() ?? 0,
      );

  final String reply;

  /// Du plus recommandé au moins recommandé, chacun retrouvé dans le
  /// catalogue.
  final List<ListAssistantTitle> titles;

  /// Ce que l'app renvoie comme tour de l'assistant à la demande suivante.
  final String context;

  /// La demande s'en tenait au serveur : [titles] n'a que ce qu'il a, et
  /// [notOnServer] compte les idées écartées pour cela.
  final bool serverOnly;
  final int notOnServer;

  /// Les titres qu'il a cités et que le catalogue ne connaît pas.
  final int unresolved;

  /// Les titres du serveur que le compte a déjà vus, écartés par le serveur.
  final int alreadySeen;
  final int remaining;
}

/// Ce qu'un ajout groupé a créé : de quoi le défaire d'un geste.
class WatchListAddition {
  const WatchListAddition({
    required this.itemIds,
    required this.sectionIds,
    this.replaced = const [],
  });

  factory WatchListAddition.fromJson(Map<String, dynamic> json) =>
      WatchListAddition(
        itemIds: _ints(json['item_ids']),
        sectionIds: _ints(json['section_ids']),
        replaced: [
          for (final gone in json['replaced'] as List<dynamic>? ?? const [])
            if (gone is Map) Map<String, dynamic>.from(gone),
        ],
      );

  final List<int> itemIds;
  final List<int> sectionIds;

  /// Les séries entières que l'ajout a retirées pour leurs saisons, telles
  /// que le serveur les décrit : l'annulation les lui renvoie sans y toucher.
  final List<Map<String, dynamic>> replaced;

  bool get isEmpty => itemIds.isEmpty && sectionIds.isEmpty && replaced.isEmpty;

  /// Le corps de l'annulation : le résultat de l'ajout, rendu tel quel.
  Map<String, dynamic> toJson() => {
        'item_ids': itemIds,
        'section_ids': sectionIds,
        if (replaced.isNotEmpty) 'replaced': replaced,
      };

  static List<int> _ints(Object? raw) => [
        for (final v in raw as List<dynamic>? ?? const [])
          if (v is num) v.toInt(),
      ];
}

/// Les services qui peuvent répondre à l'assistant de liste.
enum ListAssistantProvider {
  pollinations,
  groq,
  gemini,
  openRouter;

  /// Un nom inconnu ou absent vaut le service d'un serveur qui n'a rien réglé
  /// (`listassistant.DefaultProvider`).
  static ListAssistantProvider parse(String? wire) => switch (wire) {
        'groq' => ListAssistantProvider.groq,
        'gemini' => ListAssistantProvider.gemini,
        'openrouter' => ListAssistantProvider.openRouter,
        _ => ListAssistantProvider.pollinations,
      };

  String get wire => switch (this) {
        ListAssistantProvider.pollinations => 'pollinations',
        ListAssistantProvider.groq => 'groq',
        ListAssistantProvider.gemini => 'gemini',
        ListAssistantProvider.openRouter => 'openrouter',
      };

  /// Le nom du service, qui ne se traduit pas.
  String get label => switch (this) {
        ListAssistantProvider.pollinations => 'Pollinations',
        ListAssistantProvider.groq => 'Groq',
        ListAssistantProvider.gemini => 'Google Gemini',
        ListAssistantProvider.openRouter => 'OpenRouter',
      };

  /// Vrai pour un service qui répond sans clé ni compte : rien à coller.
  bool get keyless => this == ListAssistantProvider.pollinations;

  /// La page où l'on crée sa clé ; null pour un service sans clé.
  String? get keysPage => switch (this) {
        ListAssistantProvider.pollinations => null,
        ListAssistantProvider.groq => 'console.groq.com/keys',
        ListAssistantProvider.gemini => 'aistudio.google.com/apikey',
        ListAssistantProvider.openRouter => 'openrouter.ai/keys',
      };
}

/// Qui peut ouvrir l'assistant de liste.
enum ListAssistantAudience {
  all,
  admins,
  picked;

  static ListAssistantAudience parse(String? wire) => switch (wire) {
        'admins' => ListAssistantAudience.admins,
        'picked' => ListAssistantAudience.picked,
        _ => ListAssistantAudience.all,
      };

  String get wire => name;
}

/// Les réglages de l'assistant de liste, lus dans ceux du serveur. La clé
/// n'en fait jamais partie : seulement le fait qu'elle est là.
class ListAssistantSettings {
  const ListAssistantSettings({
    this.enabled = false,
    this.provider = ListAssistantProvider.pollinations,
    this.apiKeySet = false,
    this.apiKeyHint,
    this.model = '',
    this.audience = ListAssistantAudience.all,
    this.users = const [],
    this.dailyLimit = 20,
    this.services = const [],
    this.ranked = false,
  });

  factory ListAssistantSettings.fromJson(Map<String, dynamic> json) =>
      ListAssistantSettings(
        enabled: json['list_assistant_enabled'] as bool? ?? false,
        provider: ListAssistantProvider.parse(
            json['list_assistant_provider'] as String?),
        apiKeySet: json['list_assistant_api_key_set'] as bool? ?? false,
        apiKeyHint: json['list_assistant_api_key_hint'] as String?,
        model: json['list_assistant_model'] as String? ?? '',
        audience: ListAssistantAudience.parse(
            json['list_assistant_audience'] as String?),
        users: [
          for (final v
              in json['list_assistant_users'] as List<dynamic>? ?? const [])
            if (v is num) v.toInt(),
        ],
        dailyLimit: (json['list_assistant_daily_limit'] as num?)?.toInt() ?? 20,
        services: ListAssistantService.listFromSettings(json),
        ranked: json['list_assistant_services'] is List,
      );

  final bool enabled;
  final ListAssistantProvider provider;
  final bool apiKeySet;

  /// Vrai quand au moins un service allumé peut répondre.
  bool get serviceReady => services.any((s) => s.enabled && s.configured);

  final String? apiKeyHint;
  final String model;
  final ListAssistantAudience audience;

  /// Les comptes choisis, quand [audience] vaut [ListAssistantAudience.picked].
  final List<int> users;
  final int dailyLimit;

  /// Tous les services, du meilleur au dernier recours (ADR
  /// 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services).
  final List<ListAssistantService> services;

  /// Faux pour un serveur d'avant le classement : il n'a qu'un service, réglé
  /// par les champs list_assistant_provider, _api_key et _model.
  final bool ranked;
}

/// Pourquoi le test de l'assistant a réussi ou échoué.
enum ListAssistantTestReason {
  ok,
  noKey,
  invalidKey,
  quota,
  noModel,
  unreachable,

  /// Un service sans clé qui refuse l'accès anonyme.
  needsKey,

  /// Le modèle n'a pas répondu dans le délai (ADR
  /// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause).
  timeout,

  /// Le fournisseur répond par une erreur de son côté (5xx).
  down,

  /// Le fournisseur refuse la demande de test, pour une autre raison que la
  /// clé, le quota ou le modèle.
  rejected,

  /// Le fournisseur répond, mais sa réponse ne se lit pas.
  badAnswer;

  static ListAssistantTestReason parse(String? wire) => switch (wire) {
        'ok' => ListAssistantTestReason.ok,
        'no_key' => ListAssistantTestReason.noKey,
        'invalid_key' => ListAssistantTestReason.invalidKey,
        'quota' => ListAssistantTestReason.quota,
        'no_model' => ListAssistantTestReason.noModel,
        'needs_key' => ListAssistantTestReason.needsKey,
        'timeout' => ListAssistantTestReason.timeout,
        'down' => ListAssistantTestReason.down,
        'rejected' => ListAssistantTestReason.rejected,
        'bad_answer' => ListAssistantTestReason.badAnswer,
        _ => ListAssistantTestReason.unreachable,
      };
}

/// Le résultat de `POST /api/settings/list-assistant/test` : le service
/// répond-il avec cette clé, et quels modèles sert-il.
class ListAssistantTest {
  const ListAssistantTest({
    required this.ok,
    required this.reason,
    this.message = '',
    this.models = const [],
    this.model = '',
    this.detail = '',
    this.saveable = false,
  });

  factory ListAssistantTest.fromJson(Map<String, dynamic> json) =>
      ListAssistantTest(
        ok: json['ok'] as bool? ?? false,
        reason: ListAssistantTestReason.parse(json['reason'] as String?),
        message: json['message'] as String? ?? '',
        models: [
          for (final m in json['models'] as List<dynamic>? ?? const [])
            if (m is String) m,
        ],
        model: json['model'] as String? ?? '',
        detail: json['detail'] as String? ?? '',
        saveable: json['saveable'] as bool? ?? false,
      );

  final bool ok;
  final ListAssistantTestReason reason;

  /// La phrase du serveur, déjà dans la langue de l'app.
  final String message;
  final List<String> models;

  /// Le modèle que le serveur retiendrait pour ce service.
  final String model;

  /// Le code HTTP et le message du fournisseur, ou la cause réseau, quand le
  /// test échoue. Déjà repris dans [message].
  final String detail;

  /// Le test a échoué, mais la clé est acceptée et le modèle existe : la
  /// lenteur, la panne ou le quota ne tiennent pas aux réglages, qui peuvent
  /// s'enregistrer.
  final bool saveable;
}
