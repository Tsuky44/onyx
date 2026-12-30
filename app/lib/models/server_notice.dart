import 'tmdb_image_url.dart';

/// Une notification écrite par le serveur dans la langue de l'app : une ligne
/// de la cloche, ou l'exemple d'un réglage (`notify.View`,
/// contract/notification_bell.json).
class ServerNotice {
  const ServerNotice({
    required this.id,
    required this.kind,
    required this.category,
    required this.title,
    required this.at,
    this.thread = '',
    this.body = '',
    this.mediaType = '',
    this.mediaTitle = '',
    this.tmdbId = 0,
    this.posterPath,
    this.backdropPath,
    this.route = '',
    this.steps = const [],
    this.facts = const [],
    this.progress,
    this.actions = const [],
    this.requestIds = const [],
    this.read = false,
    this.alert = false,
    this.quiet = false,
  });

  final int id;

  /// La sorte (`request_ready`, `new_login`…). Un serveur plus récent peut en
  /// envoyer que l'app ne connaît pas : elle s'affiche quand même.
  final String kind;
  final String category;

  /// Ce dont parle la notification : une demande n'a qu'un fil, donc qu'une
  /// ligne, qui avance.
  final String thread;
  final String title;
  final String body;
  final String mediaType;

  /// Le nom du film ou de la série, là où [title] est une phrase.
  final String mediaTitle;
  final int tmdbId;
  final String? posterPath;

  /// L'image paysage, le fond de la carte en direct de l'iPhone.
  final String? backdropPath;

  /// L'écran à ouvrir (voir `NoticeOpener`).
  final String route;
  final List<NoticeStep> steps;
  final List<NoticeFact> facts;

  /// De 0 à 100 pendant un téléchargement.
  final int? progress;
  final List<NoticeAction> actions;

  /// Les lignes du compagnon qu'une décision doit toucher.
  final List<int> requestIds;
  final DateTime at;
  final bool read;

  /// À annoncer sur l'ordinateur, app ouverte.
  final bool alert;
  final bool quiet;

  String? get posterUrl => tmdbImageUrl(posterPath, 'w342');

  String? get backdropUrl => tmdbImageUrl(backdropPath, 'w780');

  ServerNotice copyWith({bool? read}) => ServerNotice(
        id: id,
        kind: kind,
        category: category,
        thread: thread,
        title: title,
        body: body,
        mediaType: mediaType,
        mediaTitle: mediaTitle,
        tmdbId: tmdbId,
        posterPath: posterPath,
        backdropPath: backdropPath,
        route: route,
        steps: steps,
        facts: facts,
        progress: progress,
        actions: actions,
        requestIds: requestIds,
        at: at,
        read: read ?? this.read,
        alert: alert,
        quiet: quiet,
      );

  factory ServerNotice.fromJson(Map<String, dynamic> json) => ServerNotice(
        id: json['id'] as int? ?? 0,
        kind: json['kind'] as String? ?? '',
        category: json['category'] as String? ?? '',
        thread: json['thread'] as String? ?? '',
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        mediaType: json['media_type'] as String? ?? '',
        mediaTitle: json['media_title'] as String? ?? '',
        tmdbId: json['tmdb_id'] as int? ?? 0,
        posterPath: json['poster_path'] as String?,
        backdropPath: json['backdrop_path'] as String?,
        route: json['route'] as String? ?? '',
        steps: _list(json['steps'], NoticeStep.fromJson),
        facts: _list(json['facts'], NoticeFact.fromJson),
        progress: json['progress'] as int?,
        actions: _list(json['actions'], NoticeAction.fromJson),
        requestIds: [
          for (final id in json['request_ids'] as List? ?? const [])
            if (id is int) id,
        ],
        at: DateTime.tryParse(json['at'] as String? ?? '')?.toLocal() ??
            DateTime.now(),
        read: json['read'] as bool? ?? false,
        alert: json['alert'] as bool? ?? false,
        quiet: json['quiet'] as bool? ?? false,
      );
}

List<T> _list<T>(Object? raw, T Function(Map<String, dynamic>) parse) => [
      for (final item in raw as List? ?? const [])
        if (item is Map) parse(Map<String, dynamic>.from(item)),
    ];

enum NoticeStepState { done, current, failed, todo }

/// Une étape du parcours d'une demande, avec son heure (« 21:03 »).
class NoticeStep {
  const NoticeStep(this.label, this.state, {this.at = ''});

  final String label;
  final NoticeStepState state;

  /// Vide tant que l'étape n'est pas passée.
  final String at;

  factory NoticeStep.fromJson(Map<String, dynamic> json) => NoticeStep(
        json['label'] as String? ?? '',
        NoticeStepState.values.asNameMap()[json['state']] ??
            NoticeStepState.todo,
        at: json['at'] as String? ?? '',
      );
}

/// Une ligne de détail : « Qualité », « 4K ».
class NoticeFact {
  const NoticeFact(this.label, this.value);

  final String label;
  final String value;

  factory NoticeFact.fromJson(Map<String, dynamic> json) => NoticeFact(
      json['label'] as String? ?? '', json['value'] as String? ?? '');
}

/// Un bouton sous la notification.
class NoticeAction {
  const NoticeAction(this.id, this.label);

  static const String open = 'open';
  static const String watch = 'watch';
  static const String approve = 'approve';
  static const String decline = 'decline';

  final String id;
  final String label;

  factory NoticeAction.fromJson(Map<String, dynamic> json) => NoticeAction(
      json['id'] as String? ?? '', json['label'] as String? ?? '');
}

/// La cloche d'un compte, la plus récente d'abord.
class ServerBell {
  const ServerBell({required this.revision, required this.items});

  /// À redonner pour attendre la suite.
  final int revision;
  final List<ServerNotice> items;

  factory ServerBell.fromJson(Map<String, dynamic> json) => ServerBell(
        revision: json['revision'] as int? ?? 0,
        items: _list(json['items'], ServerNotice.fromJson),
      );
}
