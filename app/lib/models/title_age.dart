/// L'âge conseillé d'un film ou d'une série
/// (ADR 2026-12-18-fytroz-profil-enfant).
class TitleAge {
  const TitleAge({this.tmdbAge, this.manualAge});

  /// Lu dans les classifications de TMDB. Null : aucune, ou pas encore lue.
  final int? tmdbAge;

  /// Choisi sur ce serveur ; il passe avant [tmdbAge].
  final int? manualAge;

  factory TitleAge.fromJson(Map<String, dynamic> json) => TitleAge(
        tmdbAge: json['tmdb_age'] as int?,
        manualAge: json['manual_age'] as int?,
      );
}
