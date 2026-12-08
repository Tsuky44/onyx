import '../../models/models.dart';

/// Ce que la fiche d'une série choisit en s'ouvrant : sa saison, et l'épisode
/// qu'elle lance d'elle-même. Hors de l'écran pour se tester sans lui.

/// La saison sur laquelle la fiche s'ouvre : [wanted] quand on vient pour
/// elle (une saison rangée seule dans une liste, ADR
/// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste), sinon celle de
/// l'épisode à reprendre, sinon la première qui a des fichiers, sinon la
/// première.
Media? openingSeason(
  List<Media> seasons,
  ShowResumeResponse? resume, {
  int? wanted,
}) {
  if (seasons.isEmpty) return null;
  if (wanted != null) {
    for (final season in seasons) {
      if (season.effectiveSeasonNumber == wanted) return season;
    }
  }
  final episode = resume != null && resume.hasEpisode ? resume.episode : null;
  if (episode != null) {
    if (resume!.seasonId != null) {
      for (final season in seasons) {
        if (season.id == resume.seasonId) return season;
      }
    }
    // Une saison virtuelle a l'identifiant 0 : elle se retrouve par le
    // numéro de saison de l'épisode.
    final seasonNum = episode.media.effectiveSeasonNumber;
    if (seasonNum != null) {
      for (final season in seasons) {
        if (season.effectiveSeasonNumber == seasonNum) return season;
      }
    }
  }
  return seasons.firstWhere((s) => s.isAvailable,
      orElse: () => seasons.first);
}

/// [selected] retrouvé dans [seasons] fraîchement relues : par identité, par
/// id, puis par numéro (une saison virtuelle a l'id 0).
Media? resolveShowSeason(List<Media> seasons, Media? selected) {
  if (selected == null || seasons.isEmpty) return null;
  for (final s in seasons) {
    if (identical(s, selected) || s.id == selected.id && s.id > 0) {
      return s;
    }
    if (s.effectiveSeasonNumber != null &&
        s.effectiveSeasonNumber == selected.effectiveSeasonNumber) {
      return s;
    }
  }
  return selected;
}

/// L'épisode que la fiche lance d'elle-même : celui à reprendre, sinon le
/// premier qui se lit. Venue pour une saison ([season], dont [episodes] sont
/// les épisodes), elle ne reprend que dans cette saison : sinon son premier
/// épisode pas encore terminé, sinon son premier.
HomeMediaItem? autoPlayEpisode({
  required HomeMediaItem? resume,
  required List<HomeMediaItem> episodes,
  int? season,
}) {
  final playable = [
    for (final episode in episodes)
      if (episode.isAvailable) episode,
  ];
  final first = playable.isEmpty ? null : playable.first;
  if (season == null) {
    return resume != null && resume.isAvailable ? resume : first;
  }
  if (resume != null &&
      resume.isAvailable &&
      resume.media.effectiveSeasonNumber == season) {
    return resume;
  }
  for (final episode in playable) {
    if (!episode.isFinished) return episode;
  }
  return first;
}
