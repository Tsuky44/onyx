/// Un titre vu des enfants d'un parent
/// (ADR 2026-12-18-fytroz-parent-d-un-profil-enfant).
class TitleChildren {
  const TitleChildren({this.age, this.children = const []});

  /// L'âge conseillé retenu. Null : inconnu.
  final int? age;
  final List<ChildAccess> children;

  ChildAccess? of(int childId) {
    for (final child in children) {
      if (child.id == childId) return child;
    }
    return null;
  }

  factory TitleChildren.fromJson(Map<String, dynamic> json) => TitleChildren(
        age: json['age'] as int?,
        children: [
          for (final child in json['children'] as List? ?? const [])
            ChildAccess.fromJson(child as Map<String, dynamic>),
        ],
      );
}

/// Le choix d'un parent pour un titre. Sans choix, l'âge décide.
enum ChildTitleMark { added, hidden }

/// Ce qu'un titre est pour un enfant.
class ChildAccess {
  const ChildAccess({
    required this.id,
    required this.username,
    this.added = false,
    this.hidden = false,
    this.selectionOnly = false,
    this.visible = false,
    this.canHide = false,
  });

  final int id;
  final String username;

  /// Un parent le lui a ajouté.
  final bool added;

  /// Un parent le lui a caché.
  final bool hidden;

  /// Il ne voit que les titres que ses parents lui ajoutent.
  final bool selectionOnly;

  /// Il le voit, parce qu'on le lui a ajouté ou que c'est de son âge.
  final bool visible;

  /// Le serveur sait cacher un titre : il le dit en envoyant `hidden`.
  final bool canHide;

  factory ChildAccess.fromJson(Map<String, dynamic> json) => ChildAccess(
        id: json['id'] as int,
        username: json['username'] as String? ?? '',
        added: json['added'] == true,
        hidden: json['hidden'] == true,
        selectionOnly: json['selection_only'] == true,
        visible: json['visible'] == true,
        canHide: json.containsKey('hidden'),
      );
}
