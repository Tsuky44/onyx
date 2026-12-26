import 'media.dart';

/// Une des « idées pour ce soir » : un film ou une série du serveur que le compte
/// n'a pas vus (`GET /api/tonight`, contract/tonight.json).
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

  factory TonightIdea.fromJson(Map<String, dynamic> json) => TonightIdea(
        media: Media.fromJson(Map<String, dynamic>.from(json['media'] as Map)),
        genreIds:
            (json['genres'] as List?)?.whereType<int>().toList() ?? const [],
        because: json['because'] as String? ?? '',
      );

  /// Vide quand le serveur n'a plus rien à proposer. Un serveur d'avant n'a
  /// qu'une idée, sous `idea`.
  static List<TonightIdea> listFromResponse(Map<String, dynamic> json) {
    final ideas = json['ideas'] as List? ?? [json['idea']];
    return [
      for (final idea in ideas)
        if (idea is Map) TonightIdea.fromJson(Map<String, dynamic>.from(idea)),
    ];
  }
}
