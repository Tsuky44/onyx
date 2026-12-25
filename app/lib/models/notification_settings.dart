import 'server_notice.dart';
import 'user.dart' show AccountRef;

/// Combien de notifications : le même nombre qu'au serveur (`notify.Level`).
enum NoticeLevel {
  essential(1),
  balanced(2),
  all(3);

  const NoticeLevel(this.value);
  final int value;

  static NoticeLevel fromJson(Object? value) => values.firstWhere(
        (level) => level.value == value,
        orElse: () => NoticeLevel.balanced,
      );
}

/// Où une sorte arrive.
class NoticeChannels {
  const NoticeChannels({
    required this.phone,
    required this.desktop,
    required this.bell,
  });

  final bool phone;
  final bool desktop;
  final bool bell;

  bool get any => phone || desktop || bell;

  NoticeChannels copyWith({bool? phone, bool? desktop, bool? bell}) =>
      NoticeChannels(
        phone: phone ?? this.phone,
        desktop: desktop ?? this.desktop,
        bell: bell ?? this.bell,
      );

  factory NoticeChannels.fromJson(Map<String, dynamic> json) => NoticeChannels(
        phone: json['phone'] as bool? ?? false,
        desktop: json['desktop'] as bool? ?? false,
        bell: json['bell'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() =>
      {'phone': phone, 'desktop': desktop, 'bell': bell};

  @override
  bool operator ==(Object other) =>
      other is NoticeChannels &&
      other.phone == phone &&
      other.desktop == desktop &&
      other.bell == bell;

  @override
  int get hashCode => Object.hash(phone, desktop, bell);
}

/// Les exceptions au niveau choisi, par sorte.
typedef NoticeOverrides = Map<String, NoticeChannels>;

NoticeOverrides _overrides(Object? raw) => {
      if (raw is Map)
        for (final entry in raw.entries)
          if (entry.value is Map)
            '${entry.key}': NoticeChannels.fromJson(
                Map<String, dynamic>.from(entry.value as Map)),
    };

Map<String, dynamic> _overridesJson(NoticeOverrides overrides) =>
    {for (final entry in overrides.entries) entry.key: entry.value.toJson()};

/// Une sorte de notification, avec un exemple écrit par le serveur : l'aperçu
/// montre le texte que la vraie notification aura.
class NoticeKind {
  const NoticeKind({
    required this.kind,
    required this.category,
    required this.level,
    required this.label,
    required this.channels,
    required this.sample,
    this.urgent = false,
  });

  final String kind;
  final String category;

  /// Le niveau à partir duquel elle arrive sur le téléphone et l'ordinateur.
  final NoticeLevel level;
  final String label;

  /// Passe pendant le silence et pendant un film.
  final bool urgent;

  /// Où elle arrive pour le compte, tout compte fait.
  final NoticeChannels channels;
  final ServerNotice sample;

  factory NoticeKind.fromJson(Map<String, dynamic> json) => NoticeKind(
        kind: json['kind'] as String? ?? '',
        category: json['category'] as String? ?? '',
        level: NoticeLevel.fromJson(json['level']),
        label: json['label'] as String? ?? '',
        urgent: json['urgent'] as bool? ?? false,
        channels: NoticeChannels.fromJson(
            Map<String, dynamic>.from(json['channels'] as Map? ?? const {})),
        sample: ServerNotice.fromJson(
            Map<String, dynamic>.from(json['sample'] as Map? ?? const {})),
      );

  static List<NoticeKind> listFromJson(Object? raw) => [
        for (final item in raw as List? ?? const [])
          if (item is Map)
            NoticeKind.fromJson(Map<String, dynamic>.from(item)),
      ];
}

/// Ce qu'un niveau et des exceptions donnent pour [kind] : la règle de
/// `notify.Settings.Channels`, refaite ici pour qu'un bouton réponde sans
/// attendre le serveur. La cloche garde tout, sauf exception.
NoticeChannels channelsFor(
    NoticeKind kind, NoticeLevel level, NoticeOverrides overrides) {
  final exception = overrides[kind.kind];
  if (exception != null) return exception;
  final on = kind.level.value <= level.value;
  return NoticeChannels(phone: on, desktop: on, bell: true);
}

/// Ce que le compte a changé pour lui seul.
class PersonalNotices {
  const PersonalNotices({
    this.level,
    this.overrides = const {},
    this.quietOn = false,
    this.quietFrom = '23:00',
    this.quietTo = '08:00',
    this.notDuringFilm = true,
    this.groupByTitle = true,
    this.utcOffset,
  });

  /// Null : celui du groupe.
  final NoticeLevel? level;
  final NoticeOverrides overrides;
  final bool quietOn;

  /// « 23:00 », à l'heure de [utcOffset].
  final String quietFrom;
  final String quietTo;
  final bool notDuringFilm;
  final bool groupByTitle;

  /// Le décalage de l'heure locale, en minutes.
  final int? utcOffset;

  PersonalNotices copyWith({
    NoticeLevel? Function()? level,
    NoticeOverrides? overrides,
    bool? quietOn,
    String? quietFrom,
    String? quietTo,
    bool? notDuringFilm,
    bool? groupByTitle,
    int? utcOffset,
  }) =>
      PersonalNotices(
        level: level == null ? this.level : level(),
        overrides: overrides ?? this.overrides,
        quietOn: quietOn ?? this.quietOn,
        quietFrom: quietFrom ?? this.quietFrom,
        quietTo: quietTo ?? this.quietTo,
        notDuringFilm: notDuringFilm ?? this.notDuringFilm,
        groupByTitle: groupByTitle ?? this.groupByTitle,
        utcOffset: utcOffset ?? this.utcOffset,
      );

  factory PersonalNotices.fromJson(Map<String, dynamic> json) =>
      PersonalNotices(
        level:
            json['level'] == null ? null : NoticeLevel.fromJson(json['level']),
        overrides: _overrides(json['overrides']),
        quietOn: json['quiet_on'] as bool? ?? false,
        quietFrom: json['quiet_from'] as String? ?? '23:00',
        quietTo: json['quiet_to'] as String? ?? '08:00',
        notDuringFilm: json['not_during_film'] as bool? ?? true,
        groupByTitle: json['group_by_title'] as bool? ?? true,
        utcOffset: json['utc_offset'] as int?,
      );

  Map<String, dynamic> toJson() => {
        'level': level?.value,
        'overrides': _overridesJson(overrides),
        'quiet_on': quietOn,
        'quiet_from': quietFrom,
        'quiet_to': quietTo,
        'not_during_film': notDuringFilm,
        'group_by_title': groupByTitle,
        'utc_offset': utcOffset,
      };
}

/// Un téléphone du compte qui reçoit les notifications.
class NoticeDevice {
  const NoticeDevice({
    required this.id,
    required this.name,
    required this.client,
    required this.enabled,
    required this.current,
    required this.follows,
  });

  final int id;
  final String name;
  final String client;
  final bool enabled;

  /// Celui d'où l'on regarde.
  final bool current;

  /// Faux : son app est trop ancienne pour suivre les réglages du compte.
  final bool follows;

  NoticeDevice copyWith({bool? enabled}) => NoticeDevice(
        id: id,
        name: name,
        client: client,
        enabled: enabled ?? this.enabled,
        current: current,
        follows: follows,
      );

  factory NoticeDevice.fromJson(Map<String, dynamic> json) => NoticeDevice(
        id: json['id'] as int? ?? 0,
        name: json['name'] as String? ?? '',
        client: json['client'] as String? ?? '',
        enabled: json['enabled'] as bool? ?? false,
        current: json['current'] as bool? ?? false,
        follows: json['follows'] as bool? ?? false,
      );
}

/// La page « Notifications » du compte (contract/notification_settings.json).
class NotificationSettings {
  const NotificationSettings({
    required this.groupName,
    required this.groupLevel,
    required this.canAdjust,
    required this.custom,
    required this.level,
    required this.personal,
    required this.devices,
    required this.kinds,
    required this.push,
  });

  /// Vide : le groupe de départ, que l'app nomme « Tout le monde ».
  final String groupName;
  final NoticeLevel groupLevel;

  /// Le groupe laisse la personne changer ses réglages.
  final bool canAdjust;

  /// La personne s'est écartée de son groupe.
  final bool custom;
  final NoticeLevel level;
  final PersonalNotices personal;
  final List<NoticeDevice> devices;
  final List<NoticeKind> kinds;

  /// Le serveur sait envoyer aux téléphones.
  final bool push;

  NotificationSettings copyWith({
    PersonalNotices? personal,
    NoticeLevel? level,
    bool? custom,
    List<NoticeDevice>? devices,
  }) =>
      NotificationSettings(
        groupName: groupName,
        groupLevel: groupLevel,
        canAdjust: canAdjust,
        custom: custom ?? this.custom,
        level: level ?? this.level,
        personal: personal ?? this.personal,
        devices: devices ?? this.devices,
        kinds: kinds,
        push: push,
      );

  /// Où [kind] arrive avec les choix de l'écran. Une personne qui n'a choisi
  /// ni niveau ni exception pour cette sorte garde ce que dit son groupe, que
  /// le serveur a déjà calculé.
  NoticeChannels channelsOf(NoticeKind kind) {
    final own = personal.overrides[kind.kind];
    if (own != null) return own;
    final chosen = personal.level;
    return chosen == null
        ? kind.channels
        : channelsFor(kind, chosen, const {});
  }

  factory NotificationSettings.fromJson(Map<String, dynamic> json) {
    final group = Map<String, dynamic>.from(json['group'] as Map? ?? const {});
    return NotificationSettings(
      groupName: group['name'] as String? ?? '',
      groupLevel: NoticeLevel.fromJson(group['level']),
      canAdjust: group['can_adjust'] as bool? ?? true,
      custom: json['custom'] as bool? ?? false,
      level: NoticeLevel.fromJson(json['level']),
      personal: PersonalNotices.fromJson(
          Map<String, dynamic>.from(json['personal'] as Map? ?? const {})),
      devices: [
        for (final item in json['devices'] as List? ?? const [])
          if (item is Map)
            NoticeDevice.fromJson(Map<String, dynamic>.from(item)),
      ],
      kinds: NoticeKind.listFromJson(json['kinds']),
      push: json['push'] as bool? ?? false,
    );
  }
}

/// Un groupe : des personnes, et ce qu'elles reçoivent tant qu'elles n'ont
/// rien changé.
class NoticeGroup {
  const NoticeGroup({
    required this.id,
    required this.name,
    required this.level,
    this.overrides = const {},
    this.canAdjust = true,
    this.isDefault = false,
    this.members = const [],
  });

  final int id;

  /// Vide : le groupe de départ, que l'app nomme « Tout le monde ».
  final String name;
  final NoticeLevel level;
  final NoticeOverrides overrides;
  final bool canAdjust;

  /// Les nouveaux comptes y entrent.
  final bool isDefault;
  final List<int> members;

  NoticeGroup copyWith({
    String? name,
    NoticeLevel? level,
    NoticeOverrides? overrides,
    bool? canAdjust,
    bool? isDefault,
    List<int>? members,
  }) =>
      NoticeGroup(
        id: id,
        name: name ?? this.name,
        level: level ?? this.level,
        overrides: overrides ?? this.overrides,
        canAdjust: canAdjust ?? this.canAdjust,
        isDefault: isDefault ?? this.isDefault,
        members: members ?? this.members,
      );

  factory NoticeGroup.fromJson(Map<String, dynamic> json) => NoticeGroup(
        id: json['id'] as int? ?? 0,
        name: json['name'] as String? ?? '',
        level: NoticeLevel.fromJson(json['level']),
        overrides: _overrides(json['overrides']),
        canAdjust: json['can_adjust'] as bool? ?? true,
        isDefault: json['is_default'] as bool? ?? false,
        members: [
          for (final id in json['members'] as List? ?? const [])
            if (id is int) id,
        ],
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'level': level.value,
        'overrides': _overridesJson(overrides),
        'can_adjust': canAdjust,
        'is_default': isDefault,
        'members': members,
      };
}

/// La page « Groupes » de l'administration
/// (contract/notification_groups.json).
class NoticeGroups {
  const NoticeGroups({
    required this.groups,
    required this.people,
    required this.kinds,
  });

  final List<NoticeGroup> groups;
  final List<AccountRef> people;
  final List<NoticeKind> kinds;

  factory NoticeGroups.fromJson(Map<String, dynamic> json) => NoticeGroups(
        groups: [
          for (final item in json['groups'] as List? ?? const [])
            if (item is Map)
              NoticeGroup.fromJson(Map<String, dynamic>.from(item)),
        ],
        people: AccountRef.listFromJson(json['people']),
        kinds: NoticeKind.listFromJson(json['kinds']),
      );
}
