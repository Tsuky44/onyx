import 'tonight_answer.dart';

/// Administration rights carried by an account. Mirrors the server's
/// `models.Permissions`; hiding a section on these flags is comfort only, the
/// real guard is the server middleware.
class Permissions {
  final bool manageSettings;
  final bool manageLibrary;
  final bool manageUsers;
  final bool deleteMedia;
  final bool inviteUsers;
  final bool requestMedia;

  /// Créer des liens publics vers un film ou un épisode (ADR-0037).
  final bool shareMedia;

  const Permissions({
    this.manageSettings = false,
    this.manageLibrary = false,
    this.manageUsers = false,
    this.deleteMedia = false,
    this.inviteUsers = false,
    this.requestMedia = false,
    this.shareMedia = false,
  });

  /// What the "Admin" shortcut ticks.
  static const all = Permissions(
    manageSettings: true,
    manageLibrary: true,
    manageUsers: true,
    deleteMedia: true,
    inviteUsers: true,
    requestMedia: true,
    shareMedia: true,
  );

  bool get isAdmin =>
      manageSettings &&
      manageLibrary &&
      manageUsers &&
      deleteMedia &&
      inviteUsers &&
      requestMedia &&
      shareMedia;

  /// True when nothing at all is granted — used to label an empty template.
  bool get isEmpty =>
      !manageSettings &&
      !manageLibrary &&
      !manageUsers &&
      !deleteMedia &&
      !inviteUsers &&
      !requestMedia &&
      !shareMedia;

  factory Permissions.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const Permissions();
    bool flag(String key) => json[key] == true;
    return Permissions(
      manageSettings: flag('manage_settings'),
      manageLibrary: flag('manage_library'),
      manageUsers: flag('manage_users'),
      deleteMedia: flag('delete_media'),
      inviteUsers: flag('invite_users'),
      requestMedia: flag('request_media'),
      shareMedia: flag('share_media'),
    );
  }

  Map<String, dynamic> toJson() => {
        'manage_settings': manageSettings,
        'manage_library': manageLibrary,
        'manage_users': manageUsers,
        'delete_media': deleteMedia,
        'invite_users': inviteUsers,
        'request_media': requestMedia,
        'share_media': shareMedia,
      };

  Permissions copyWith({
    bool? manageSettings,
    bool? manageLibrary,
    bool? manageUsers,
    bool? deleteMedia,
    bool? inviteUsers,
    bool? requestMedia,
    bool? shareMedia,
  }) {
    return Permissions(
      manageSettings: manageSettings ?? this.manageSettings,
      manageLibrary: manageLibrary ?? this.manageLibrary,
      manageUsers: manageUsers ?? this.manageUsers,
      deleteMedia: deleteMedia ?? this.deleteMedia,
      inviteUsers: inviteUsers ?? this.inviteUsers,
      requestMedia: requestMedia ?? this.requestMedia,
      shareMedia: shareMedia ?? this.shareMedia,
    );
  }
}

/// Un compte lié à un autre : le parent d'un profil enfant, ou son enfant.
class AccountRef {
  const AccountRef({required this.id, required this.username});

  final int id;
  final String username;

  factory AccountRef.fromJson(Map<String, dynamic> json) => AccountRef(
        id: json['id'] as int,
        username: json['username'] as String? ?? '',
      );

  static List<AccountRef> listFromJson(Object? json) => [
        for (final account in json as List? ?? const [])
          AccountRef.fromJson(account as Map<String, dynamic>),
      ];

  Map<String, dynamic> toJson() => {'id': id, 'username': username};
}

/// Le profil enfant en session, pour ce que l'app filtre seule : les
/// téléchargements.
typedef ChildViewer = ({int userId, int maxAge, bool selectionOnly});

class User {
  final int id;
  final String username;

  /// The first account created on a server. Asymmetric on purpose: the owner
  /// can demote any admin, nobody can demote the owner.
  final bool isOwner;
  final Permissions permissions;

  /// Rights the invitation links of this account will hand out. Set by an
  /// admin, never by the inviter — that is what keeps `inviteUsers` from being
  /// a path to admin.
  final Permissions inviteGrants;

  /// Le compte a configuré la validation en deux étapes (ADR-0041).
  final bool otpEnabled;

  /// L'image de profil telle que le serveur la décrit : vide, « preset:… » ou
  /// « photo:… ». [ProfileAvatar.parse] la lit (ADR-0078).
  final String avatar;

  /// Le jour où le compte est né sur ce serveur. Null pour un compte plus
  /// ancien que la date et sans trace, ou un serveur qui ne la dit pas.
  final DateTime? createdAt;

  /// « Qui regarde ? » demande le code de ce profil avant de l'ouvrir.
  final bool profileLocked;

  /// Le serveur sait renommer le compte et poser un code sur son profil
  /// (capacité `account_profile`) : il le dit en envoyant `profile_locked`.
  final bool canEditProfile;

  /// L'âge d'un profil enfant, 0 pour un compte ordinaire. Le serveur ne lui
  /// montre que les titres conseillés jusqu'à cet âge et ne lui laisse aucun
  /// droit (ADR 2026-12-18-fytroz-profil-enfant) : l'app n'a rien à filtrer,
  /// sauf ce qui est déjà sur l'appareil.
  final int childMaxAge;

  /// Le serveur connaît les profils enfants et l'âge conseillé des titres : il
  /// le dit en envoyant `child_max_age`.
  final bool supportsChildMode;

  bool get isChild => childMaxAge > 0;

  /// Ce profil enfant ne voit que les titres que ses parents lui ajoutent.
  final bool childSelectionOnly;

  /// Le serveur a une page par enfant, avec son temps d'écran : il le dit en
  /// envoyant `child_selection_only` (ADR 2026-12-18-fytroz-la-page-de-l-enfant).
  final bool supportsChildPage;

  ChildViewer? get asChild => isChild
      ? (userId: id, maxAge: childMaxAge, selectionOnly: childSelectionOnly)
      : null;

  /// Les parents d'un profil enfant, qui lui ajoutent des titres (ADR
  /// 2026-12-18-fytroz-parent-d-un-profil-enfant).
  final List<AccountRef> guardians;

  /// Les profils enfants dont ce compte est un parent.
  final List<AccountRef> children;

  /// Les enfants dont ce compte peut ouvrir la page.
  List<AccountRef> get managedChildren =>
      supportsChildPage ? children : const [];

  /// Le serveur sait donner des parents à un profil enfant : il le dit en
  /// envoyant `guardians`.
  final bool supportsGuardians;

  /// Qui a coupé les idées pour ce soir de ce compte ; nul quand il en a.
  /// Jamais [TonightOff.server], qui ne dépend pas d'un compte.
  final TonightOff? tonightOff;

  /// Le serveur sait les couper compte par compte : il le dit en envoyant
  /// `tonight_off`.
  final bool supportsTonightChoice;

  User({
    required this.id,
    required this.username,
    this.isOwner = false,
    this.permissions = const Permissions(),
    this.inviteGrants = const Permissions(),
    this.otpEnabled = false,
    this.avatar = '',
    this.createdAt,
    this.profileLocked = false,
    this.canEditProfile = false,
    this.childMaxAge = 0,
    this.supportsChildMode = false,
    this.childSelectionOnly = false,
    this.supportsChildPage = false,
    this.guardians = const [],
    this.children = const [],
    this.supportsGuardians = false,
    this.tonightOff,
    this.supportsTonightChoice = false,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as int,
      username: json['username'] as String,
      isOwner: json['is_owner'] == true,
      permissions:
          Permissions.fromJson(json['permissions'] as Map<String, dynamic>?),
      inviteGrants:
          Permissions.fromJson(json['invite_grants'] as Map<String, dynamic>?),
      otpEnabled: json['otp_enabled'] == true,
      avatar: json['avatar'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '')?.toLocal(),
      profileLocked: json['profile_locked'] == true,
      canEditProfile: json.containsKey('profile_locked'),
      childMaxAge: json['child_max_age'] as int? ?? 0,
      supportsChildMode: json.containsKey('child_max_age'),
      childSelectionOnly: json['child_selection_only'] == true,
      supportsChildPage: json.containsKey('child_selection_only'),
      guardians: AccountRef.listFromJson(json['guardians']),
      children: AccountRef.listFromJson(json['children']),
      supportsGuardians: json.containsKey('guardians'),
      tonightOff: TonightOff.parse(json['tonight_off']),
      supportsTonightChoice: json.containsKey('tonight_off'),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'is_owner': isOwner,
      'permissions': permissions.toJson(),
      'invite_grants': inviteGrants.toJson(),
      'otp_enabled': otpEnabled,
      'avatar': avatar,
      if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
      if (canEditProfile) 'profile_locked': profileLocked,
      if (supportsChildMode) 'child_max_age': childMaxAge,
      if (supportsChildPage) 'child_selection_only': childSelectionOnly,
      if (supportsGuardians) ...{
        'guardians': [for (final account in guardians) account.toJson()],
        'children': [for (final account in children) account.toJson()],
      },
      if (supportsTonightChoice) 'tonight_off': tonightOff?.name ?? '',
    };
  }
}

/// A single-use registration link.
class Invitation {
  final String token;
  final int inviterId;
  final String inviter;
  final Permissions grants;

  /// pending | used | revoked | expired — computed server-side.
  final String status;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final String usedBy;

  Invitation({
    required this.token,
    required this.inviterId,
    required this.inviter,
    required this.grants,
    required this.status,
    this.createdAt,
    this.expiresAt,
    this.usedBy = '',
  });

  bool get isPending => status == 'pending';

  factory Invitation.fromJson(Map<String, dynamic> json) {
    DateTime? parse(dynamic raw) =>
        raw is String && raw.isNotEmpty ? DateTime.tryParse(raw) : null;
    return Invitation(
      token: json['token'] as String? ?? '',
      inviterId: json['inviter_id'] as int? ?? 0,
      inviter: json['inviter'] as String? ?? '',
      grants: Permissions.fromJson(json['grants'] as Map<String, dynamic>?),
      status: json['status'] as String? ?? 'pending',
      createdAt: parse(json['created_at']),
      expiresAt: parse(json['expires_at']),
      usedBy: json['used_by'] as String? ?? '',
    );
  }
}
