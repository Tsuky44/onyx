import 'server_notice.dart';
import 'user.dart' show AccountRef;

/// Une sorte de notification, avec un exemple écrit par le serveur : l'aperçu
/// montre le texte que la vraie notification aura.
class NoticeKind {
  const NoticeKind({
    required this.kind,
    required this.category,
    required this.label,
    required this.on,
    required this.sample,
    this.urgent = false,
  });

  final String kind;
  final String category;

  final String label;

  /// Passe pendant le silence et pendant un film.
  final bool urgent;

  /// Elle est dans le groupe du compte. Dans la page des groupes : ce que dit un
  /// groupe qui n'a rien choisi pour elle.
  final bool on;
  final ServerNotice sample;

  factory NoticeKind.fromJson(Map<String, dynamic> json) => NoticeKind(
        kind: json['kind'] as String? ?? '',
        category: json['category'] as String? ?? '',
        label: json['label'] as String? ?? '',
        urgent: json['urgent'] as bool? ?? false,
        on: json['on'] as bool? ?? false,
        sample: ServerNotice.fromJson(
            Map<String, dynamic>.from(json['sample'] as Map? ?? const {})),
      );

  static List<NoticeKind> listFromJson(Object? raw) => [
        for (final item in raw as List? ?? const [])
          if (item is Map)
            NoticeKind.fromJson(Map<String, dynamic>.from(item)),
      ];
}

/// Ce que le compte règle pour lui : le moment. Les sortes, son groupe les
/// décide.
class PersonalNotices {
  const PersonalNotices({
    this.quietOn = false,
    this.quietFrom = '23:00',
    this.quietTo = '08:00',
    this.notDuringFilm = true,
    this.groupByTitle = true,
    this.utcOffset,
  });

  final bool quietOn;

  /// « 23:00 », à l'heure de [utcOffset].
  final String quietFrom;
  final String quietTo;
  final bool notDuringFilm;
  final bool groupByTitle;

  /// Le décalage de l'heure locale, en minutes.
  final int? utcOffset;

  PersonalNotices copyWith({
    bool? quietOn,
    String? quietFrom,
    String? quietTo,
    bool? notDuringFilm,
    bool? groupByTitle,
    int? utcOffset,
  }) =>
      PersonalNotices(
        quietOn: quietOn ?? this.quietOn,
        quietFrom: quietFrom ?? this.quietFrom,
        quietTo: quietTo ?? this.quietTo,
        notDuringFilm: notDuringFilm ?? this.notDuringFilm,
        groupByTitle: groupByTitle ?? this.groupByTitle,
        utcOffset: utcOffset ?? this.utcOffset,
      );

  factory PersonalNotices.fromJson(Map<String, dynamic> json) =>
      PersonalNotices(
        quietOn: json['quiet_on'] as bool? ?? false,
        quietFrom: json['quiet_from'] as String? ?? '23:00',
        quietTo: json['quiet_to'] as String? ?? '08:00',
        notDuringFilm: json['not_during_film'] as bool? ?? true,
        groupByTitle: json['group_by_title'] as bool? ?? true,
        utcOffset: json['utc_offset'] as int?,
      );

  Map<String, dynamic> toJson() => {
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

/// La page « Mes notifications » (contract/notification_settings.json).
class NotificationSettings {
  const NotificationSettings({
    required this.groupName,
    required this.personal,
    required this.devices,
    required this.kinds,
    required this.push,
  });

  /// Vide : le groupe de départ, que l'app nomme « Tout le monde ».
  final String groupName;
  final PersonalNotices personal;
  final List<NoticeDevice> devices;

  /// Celles qui peuvent concerner le compte ; [NoticeKind.on] dit s'il les
  /// reçoit.
  final List<NoticeKind> kinds;

  /// Le serveur sait envoyer aux téléphones.
  final bool push;

  NotificationSettings copyWith({
    PersonalNotices? personal,
    List<NoticeDevice>? devices,
  }) =>
      NotificationSettings(
        groupName: groupName,
        personal: personal ?? this.personal,
        devices: devices ?? this.devices,
        kinds: kinds,
        push: push,
      );

  factory NotificationSettings.fromJson(Map<String, dynamic> json) {
    final group = Map<String, dynamic>.from(json['group'] as Map? ?? const {});
    return NotificationSettings(
      groupName: group['name'] as String? ?? '',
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

/// Un groupe : des comptes, et les sortes de notifications qu'ils reçoivent.
class NoticeGroup {
  const NoticeGroup({
    required this.id,
    required this.name,
    this.kinds = const {},
    this.isDefault = false,
    this.members = const [],
    this.nameServer,
  });

  final int id;

  /// Vide : le groupe de départ, que l'app nomme « Tout le monde ».
  final String name;

  /// La réponse du groupe, sorte par sorte.
  final Map<String, bool> kinds;

  /// Les nouveaux comptes y entrent.
  final bool isDefault;
  final List<int> members;

  /// Un téléphone qui suit plusieurs serveurs écrit d'où vient chaque
  /// notification. Null : le serveur est trop ancien pour le garder.
  final bool? nameServer;

  bool has(NoticeKind kind) => kinds[kind.kind] ?? kind.on;

  NoticeGroup copyWith({
    String? name,
    Map<String, bool>? kinds,
    bool? isDefault,
    List<int>? members,
    bool? nameServer,
  }) =>
      NoticeGroup(
        id: id,
        name: name ?? this.name,
        kinds: kinds ?? this.kinds,
        isDefault: isDefault ?? this.isDefault,
        members: members ?? this.members,
        nameServer: nameServer ?? this.nameServer,
      );

  factory NoticeGroup.fromJson(Map<String, dynamic> json) => NoticeGroup(
        id: json['id'] as int? ?? 0,
        name: json['name'] as String? ?? '',
        kinds: {
          for (final entry in (json['kinds'] as Map? ?? const {}).entries)
            if (entry.value case final bool on) '${entry.key}': on,
        },
        isDefault: json['is_default'] as bool? ?? false,
        members: [
          for (final id in json['members'] as List? ?? const [])
            if (id is int) id,
        ],
        nameServer: json['name_server'] as bool?,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'kinds': kinds,
        'is_default': isDefault,
        'members': members,
        if (nameServer != null) 'name_server': nameServer,
      };
}

/// La page « Notifications » de l'administration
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
