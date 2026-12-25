import 'media.dart';

/// « Une idée pour ce soir » : un film du serveur que le compte n'a pas vu
/// (`GET /api/tonight`, contract/tonight.json).
class TonightIdea {
  const TonightIdea({
    required this.media,
    this.genreIds = const [],
    this.because = '',
  });

  final Media media;

  /// Numéros TMDB, à nommer avec `tmdbGenreLabel`.
  final List<int> genreIds;

  /// Le titre déjà vu qui explique l'idée. Vide quand rien ne lui ressemble.
  final String because;

  /// Null quand le serveur n'a plus rien à proposer.
  static TonightIdea? fromResponse(Map<String, dynamic> json) {
    final idea = json['idea'];
    if (idea is! Map) return null;
    return TonightIdea(
      media: Media.fromJson(Map<String, dynamic>.from(idea['media'] as Map)),
      genreIds: (idea['genres'] as List?)?.whereType<int>().toList() ?? const [],
      because: idea['because'] as String? ?? '',
    );
  }
}
