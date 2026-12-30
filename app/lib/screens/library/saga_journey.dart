import '../../models/models.dart';

/// Où en est le compte sur un film d'une saga.
enum SagaStepState {
  /// La bibliothèque n'est pas encore lue : ne rien affirmer.
  unknown,
  watched,
  inProgress,

  /// Le prochain film à voir, dans une saga déjà commencée.
  next,
  toWatch,

  /// Le film n'est pas sur le serveur.
  missing,
}

/// Un film de la saga et où en est le compte.
class SagaStep {
  const SagaStep({required this.item, required this.state, this.progress});

  final CatalogItem item;
  final SagaStepState state;

  /// Avancement entre 0 et 1, seulement pour [SagaStepState.inProgress].
  final double? progress;

  bool get isWatched => state == SagaStepState.watched;

  /// Le film où l'on en est : celui que la page met en avant.
  bool get isCurrent =>
      state == SagaStepState.inProgress || state == SagaStepState.next;
}

/// Ce que la bibliothèque sait des titres d'une page de saga.
///
/// Un film en plusieurs copies n'a qu'une entrée dans la bibliothèque, qui peut
/// porter un autre identifiant que celui rendu avec la saga : il se retrouve
/// alors par son identifiant TMDB. Une copie vue suffit, le film l'est.
class SagaLibrary {
  SagaLibrary({
    required List<HomeMediaItem> movies,
    required List<Media> shows,
    required Iterable<CatalogItem> titles,
  }) : isLoaded = movies.isNotEmpty {
    final ids = {for (final title in titles) title.localId ?? 0};
    final tmdbIds = {for (final title in titles) title.tmdbId};
    for (final movie in movies) {
      final tmdbId = movie.media.tmdbId ?? 0;
      if (ids.contains(movie.media.id)) _byId[movie.media.id] = movie;
      if (tmdbId > 0 && tmdbIds.contains(tmdbId)) _byTmdb[tmdbId] = movie;
    }
    for (final show in shows) {
      if (show.isFullyWatched && ids.contains(show.id)) {
        _watchedShows.add(show.id);
      }
    }
  }

  /// Faux tant que les films du serveur ne sont pas lus.
  final bool isLoaded;

  final Map<int, HomeMediaItem> _byId = {};
  final Map<int, HomeMediaItem> _byTmdb = {};
  final Set<int> _watchedShows = {};

  HomeMediaItem? filmOf(CatalogItem title) =>
      title.isOwned && title.mediaType == MediaType.movie
          ? _byId[title.localId] ?? _byTmdb[title.tmdbId]
          : null;

  bool isWatched(CatalogItem title) {
    if (!title.isOwned) return false;
    if (title.mediaType != MediaType.movie) {
      return _watchedShows.contains(title.localId);
    }
    final film = filmOf(title);
    return film != null && _copies(film).any((copy) => copy.isFinished);
  }

  /// La copie commencée d'un film pas encore vu.
  HomeMediaItem? startedCopy(CatalogItem title) {
    final film = filmOf(title);
    if (film == null || isWatched(title)) return null;
    for (final copy in _copies(film)) {
      if (copy.percentWatched > 0) return copy;
    }
    return null;
  }

  static Iterable<HomeMediaItem> _copies(HomeMediaItem film) =>
      [film, for (final version in film.media.versions) version.item];
}

/// Le parcours d'une saga : ses films dans l'ordre de sortie, où en est le
/// compte sur chacun, et celui à lancer (ADR
/// 2026-12-30-fytroz-le-parcours-d-une-saga).
class SagaJourney {
  const SagaJourney._(
      {required this.steps, required this.isKnown, this.resume});

  /// [continueWatching] est la rangée « Reprendre » du serveur : c'est lui qui
  /// sait quel film a été regardé en dernier, la bibliothèque ne le dit pas.
  factory SagaJourney.of({
    required List<CatalogItem> parts,
    required SagaLibrary library,
    List<HomeMediaItem> continueWatching = const [],
  }) {
    if (!library.isLoaded) {
      return SagaJourney._(isKnown: false, steps: [
        for (final part in parts)
          SagaStep(
            item: part,
            state: part.isOwned ? SagaStepState.unknown : SagaStepState.missing,
          ),
      ]);
    }

    final target = _target(parts, library, continueWatching);
    final begun = parts.any((part) =>
        library.isWatched(part) || library.startedCopy(part) != null);
    return SagaJourney._(
      isKnown: true,
      resume: target < 0
          ? null
          : library.startedCopy(parts[target]) ?? library.filmOf(parts[target]),
      steps: [
        for (final (index, part) in parts.indexed)
          _step(part, library, isNext: begun && index == target),
      ],
    );
  }

  final List<SagaStep> steps;

  /// Faux tant que la bibliothèque n'est pas lue.
  final bool isKnown;

  /// Le film que lance le bouton de la page ; nul quand tout est vu.
  final HomeMediaItem? resume;

  int get watchedCount => steps.where((step) => step.isWatched).length;

  /// Une saga sans aucun film sur le serveur n'a pas d'avancement à montrer.
  bool get hasProgress =>
      isKnown && steps.any((step) => step.state != SagaStepState.missing);

  static SagaStep _step(CatalogItem part, SagaLibrary library,
      {required bool isNext}) {
    if (!part.isOwned) {
      return SagaStep(item: part, state: SagaStepState.missing);
    }
    if (library.isWatched(part)) {
      return SagaStep(item: part, state: SagaStepState.watched);
    }
    final started = library.startedCopy(part);
    if (started != null) {
      return SagaStep(
        item: part,
        state: SagaStepState.inProgress,
        progress: started.percentWatched,
      );
    }
    return SagaStep(
      item: part,
      state: isNext ? SagaStepState.next : SagaStepState.toWatch,
    );
  }

  /// Le rang du film à lancer, ou -1.
  static int _target(List<CatalogItem> parts, SagaLibrary library,
      List<HomeMediaItem> continueWatching) {
    bool playable(CatalogItem part) =>
        library.filmOf(part) != null && !library.isWatched(part);

    for (final item in continueWatching) {
      if (item.media.type != MediaType.movie) continue;
      final rank = parts.indexWhere((part) =>
          playable(part) &&
          (part.localId == item.media.id || part.tmdbId == item.media.tmdbId));
      if (rank >= 0) return rank;
    }
    final started =
        parts.indexWhere((part) => library.startedCopy(part) != null);
    if (started >= 0) return started;
    final last = parts.lastIndexWhere(library.isWatched);
    final after = parts.indexWhere(playable, last + 1);
    return after >= 0 ? after : parts.indexWhere(playable);
  }
}
