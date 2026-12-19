import 'media.dart';
import 'server_activity.dart';
import 'user.dart';

/// Ce qu'un parent règle et lit pour un enfant (ADR
/// 2026-12-18-fytroz-la-page-de-l-enfant). Voir `server/parental/screen_time.go`.

/// La règle d'un jour de la semaine.
class DayRule {
  const DayRule({this.minutes, this.bedtime = ''});

  /// La durée du jour. Null : sans limite ; 0 : pas d'écran.
  final int? minutes;

  /// L'heure du coucher, « 20:30 » ; vide sans coucher.
  final String bedtime;

  factory DayRule.fromJson(Map<String, dynamic> json) => DayRule(
        minutes: json['minutes'] as int?,
        bedtime: json['bedtime'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {'minutes': minutes, 'bedtime': bedtime};

  @override
  bool operator ==(Object other) =>
      other is DayRule && other.minutes == minutes && other.bedtime == bedtime;

  @override
  int get hashCode => Object.hash(minutes, bedtime);
}

/// Le temps d'écran d'un enfant, jour par jour et pour la semaine.
class ScreenRules {
  const ScreenRules({this.weekMinutes, required this.days});

  static const none = ScreenRules(days: [
    DayRule(),
    DayRule(),
    DayRule(),
    DayRule(),
    DayRule(),
    DayRule(),
    DayRule(),
  ]);

  /// La durée du lundi au dimanche. Null : sans limite.
  final int? weekMinutes;

  /// Du lundi au dimanche.
  final List<DayRule> days;

  /// Les sept jours suivent la même règle.
  bool get sameEveryDay => days.every((day) => day == days.first);

  bool get isEmpty => this == none;

  ScreenRules withWeek(int? minutes) =>
      ScreenRules(weekMinutes: minutes, days: days);

  /// La même règle pour les jours [indexes], 0 étant lundi.
  ScreenRules withDays(Iterable<int> indexes, DayRule rule) => ScreenRules(
        weekMinutes: weekMinutes,
        days: [
          for (final (index, day) in days.indexed)
            indexes.contains(index) ? rule : day,
        ],
      );

  factory ScreenRules.fromJson(Map<String, dynamic> json) => ScreenRules(
        weekMinutes: json['week_minutes'] as int?,
        days: [
          for (final day in json['days'] as List? ?? const [])
            DayRule.fromJson(day as Map<String, dynamic>),
        ],
      );

  Map<String, dynamic> toJson() => {
        'week_minutes': weekMinutes,
        'days': [for (final day in days) day.toJson()],
      };

  @override
  bool operator ==(Object other) =>
      other is ScreenRules &&
      other.weekMinutes == weekMinutes &&
      other.days.length == days.length &&
      days.indexed.every((entry) => other.days[entry.$1] == entry.$2);

  @override
  int get hashCode => Object.hash(weekMinutes, Object.hashAll(days));
}

/// Ce qui arrête la lecture d'un enfant.
enum ScreenTimeOver {
  day,
  week,
  bedtime;

  /// Null quand l'enfant peut regarder. Une raison qu'on ne connaît pas
  /// encore arrête quand même : c'est le serveur qui décide.
  static ScreenTimeOver? parse(Object? raw) => switch (raw) {
        null || '' => null,
        'week' => week,
        'bedtime' => bedtime,
        _ => day,
      };
}

/// Où en est un enfant, d'après le serveur.
class ScreenTime {
  const ScreenTime({
    this.rules = ScreenRules.none,
    this.over,
    this.remaining,
    this.watchedToday = Duration.zero,
    this.watchedWeek = Duration.zero,
    this.today = const DayRule(),
    this.freeUntil,
    this.resumesAt,
    this.serverTime = '',
  });

  final ScreenRules rules;
  final ScreenTimeOver? over;

  /// Ce qu'il peut encore regarder d'affilée. Null : rien ne l'arrêtera
  /// aujourd'hui.
  final Duration? remaining;
  final Duration watchedToday;
  final Duration watchedWeek;

  /// La règle du jour en cours, qui commence à six heures.
  final DayRule today;

  /// Un parent a accordé du temps jusque-là.
  final DateTime? freeUntil;

  /// Quand la lecture reprendra. Null quand elle n'est pas arrêtée, ou
  /// qu'aucun jour n'a d'écran.
  final DateTime? resumesAt;

  /// L'heure du serveur, « 21:58 » : c'est elle qui couche l'enfant.
  final String serverTime;

  /// Le serveur vit à une autre heure que cet appareil : un conteneur sans
  /// fuseau horaire coucherait l'enfant une ou deux heures trop tard.
  bool clockDiffers(DateTime now) {
    final parts = serverTime.split(':').map(int.tryParse).toList();
    if (parts.length != 2 || parts.contains(null)) return false;
    final apart =
        (parts[0]! * 60 + parts[1]! - now.hour * 60 - now.minute).abs();
    // De part et d'autre de minuit, l'écart se compte par le plus court.
    return (apart > 720 ? 1440 - apart : apart) > 10;
  }

  factory ScreenTime.fromJson(Map<String, dynamic> json) {
    Duration seconds(Object? raw) => Duration(seconds: raw as int? ?? 0);
    DateTime? date(Object? raw) =>
        DateTime.tryParse(raw as String? ?? '')?.toLocal();
    final remaining = json['remaining_seconds'] as int?;
    return ScreenTime(
      rules: ScreenRules.fromJson(json['rules'] as Map<String, dynamic>),
      over: ScreenTimeOver.parse(json['over']),
      remaining: remaining == null ? null : Duration(seconds: remaining),
      watchedToday: seconds(json['watched_today_seconds']),
      watchedWeek: seconds(json['watched_week_seconds']),
      today: DayRule.fromJson(json['today'] as Map<String, dynamic>),
      freeUntil: date(json['free_until']),
      resumesAt: date(json['resumes_at']),
      serverTime: json['server_time'] as String? ?? '',
    );
  }
}

/// Un titre qu'un parent a ajouté ou caché à un enfant.
class ChildTitle {
  const ChildTitle({
    required this.media,
    this.hidden = false,
    this.by = '',
    required this.at,
    this.age,
  });

  final Media media;
  final bool hidden;

  /// Le parent qui l'a choisi, vide si son compte n'existe plus.
  final String by;
  final DateTime at;

  /// L'âge conseillé. Null : inconnu.
  final int? age;

  factory ChildTitle.fromJson(Map<String, dynamic> json) => ChildTitle(
        media: Media.fromJson(json['media'] as Map<String, dynamic>),
        hidden: json['hidden'] == true,
        by: json['by'] as String? ?? '',
        at: DateTime.parse(json['at'] as String).toLocal(),
        age: json['age'] as int?,
      );
}

/// La page d'un enfant, pour son parent.
class ChildPage {
  const ChildPage({
    required this.id,
    required this.username,
    this.avatar = '',
    required this.maxAge,
    this.selectionOnly = false,
    this.guardians = const [],
    this.screenTime = const ScreenTime(),
    this.titles = const [],
    this.history = const [],
  });

  final int id;
  final String username;
  final String avatar;
  final int maxAge;

  /// Il ne voit que les titres ajoutés, quel que soit leur âge.
  final bool selectionOnly;
  final List<AccountRef> guardians;
  final ScreenTime screenTime;

  /// Ajoutés ou cachés, le dernier choix d'abord.
  final List<ChildTitle> titles;
  final List<PlaybackHistoryEntry> history;

  factory ChildPage.fromJson(Map<String, dynamic> json) => ChildPage(
        id: json['id'] as int,
        username: json['username'] as String? ?? '',
        avatar: json['avatar'] as String? ?? '',
        maxAge: json['max_age'] as int? ?? 0,
        selectionOnly: json['selection_only'] == true,
        guardians: AccountRef.listFromJson(json['guardians']),
        screenTime:
            ScreenTime.fromJson(json['screen_time'] as Map<String, dynamic>),
        titles: [
          for (final title in json['titles'] as List? ?? const [])
            ChildTitle.fromJson(title as Map<String, dynamic>),
        ],
        history: [
          for (final entry in json['history'] as List? ?? const [])
            PlaybackHistoryEntry.fromJson(entry as Map<String, dynamic>),
        ],
      );
}
