import '../l10n/tr.dart';

/// Modèles UI du calendrier des sorties (« À venir »).
///
/// Ces types portent uniquement les données affichées par les vues Agenda,
/// Programme, Mois et Affiche. `CalendarProvider` les construit à partir de
/// `GET /api/calendar` (`calendar_feed.dart`).
enum CalendarEntryKind { show, movie }

/// Raison pour laquelle une sortie apparaît dans le calendrier personnel.
enum CalendarSource { watching, followed, request, server }

/// Mode d'affichage sur bureau et tablette.
enum CalendarViewMode { program, month }

/// Filtre rapide de la barre bureau (« Tout / Séries / Films / Demandés »).
enum CalendarDesktopFilter { all, shows, movies, requested }

/// Filtre principal de l'agenda mobile.
enum CalendarKindFilter { all, shows }

/// Filtre par origine de la sortie dans l'agenda mobile.
enum CalendarSourceFilter { all, mine, request, server, movie }

/// Une sortie (épisode ou film) affichée dans le calendrier.
class CalendarEntry {
  final String id;
  final String showId;
  final String title;
  final CalendarEntryKind kind;

  /// Date locale tronquée à minuit.
  final DateTime date;

  /// Ex. « S2 · É9 », « S3 · É1 · Reprise », « Film · sortie numérique ».
  final String subtitle;

  /// Nom propre de l'épisode quand TMDB le connaît (ex. « Le signal »).
  final String? episodeName;

  /// `premiere`, `finale` ou null.
  final String? episodeType;

  /// Heure optionnelle (« 03:00 », « 21:00 ») pour distinguer « Ce soir ».
  final String? timeLabel;
  final CalendarSource source;

  /// Teinte HSL de repli pour la vignette fictive tant qu'il n'y a pas
  /// d'image serveur (`posterUrl == null`).
  final double hue;
  final String? posterUrl;

  /// Fond 16:9 du titre (`backdrop_url`, commun à tous les épisodes d'une série).
  final String? backdropUrl;

  /// Photogramme 16:9 de l'épisode quand TMDB le fournit (`still_url`).
  final String? stillUrl;

  /// Déjà disponible sur le serveur : affiche la pastille « Disponible » et
  /// le bouton lecture.
  final bool ready;

  /// Identifiant média éventuel quand la fiche correspond à un titre réel.
  final int? mediaId;

  /// Identifiant TMDB du titre : ouvre la fiche de demande quand le serveur
  /// n'a pas encore le titre.
  final int? tmdbId;

  /// L'épisode déjà sur le serveur, à lancer directement.
  final int? episodeMediaId;
  final int? seasonNumber;
  final int? episodeNumber;

  const CalendarEntry({
    required this.id,
    required this.showId,
    required this.title,
    required this.kind,
    required this.date,
    required this.subtitle,
    this.episodeName,
    this.episodeType,
    this.timeLabel,
    required this.source,
    required this.hue,
    this.posterUrl,
    this.backdropUrl,
    this.stillUrl,
    this.ready = false,
    this.mediaId,
    this.tmdbId,
    this.episodeMediaId,
    this.seasonNumber,
    this.episodeNumber,
  });

  /// Libellé court d'épisode sans mention additionnelle (ex. « S2 · É9 »).
  String get shortEpisodeLabel {
    final parts = subtitle.split(' · ');
    if (parts.length <= 2) return subtitle;
    return '${parts[0]} · ${parts[1]}';
  }

  /// Image 16:9 homogène du titre (`backdropUrl`), identique d'un épisode à
  /// l'autre — sans mélanger photogramme d'épisode et affiche verticale.
  String? get landscapeImageUrl {
    final backdrop = backdropUrl;
    if (backdrop != null && backdrop.trim().isNotEmpty) return backdrop;
    return null;
  }

  /// Ligne d'épisode pour les vues Programme et Mois : « S2 · É9 · Le signal »
  /// quand le titre d'épisode est connu, sinon le code court ou le sous-titre
  /// du film (« Film · sortie numérique »).
  String get programSubtitle {
    if (kind == CalendarEntryKind.movie) return subtitle;
    final name = episodeName?.trim();
    if (name != null && name.isNotEmpty && !_isPlaceholderEpisodeName(name)) {
      return '$shortEpisodeLabel · $name';
    }
    return shortEpisodeLabel;
  }

  /// TMDB remplit les épisodes pas encore titrés par « Épisode 8 » : à côté
  /// de « S2 · É8 », ce nom ne dit rien de plus et doublait la ligne.
  static final RegExp _placeholderEpisodeName = RegExp(
    r'^[ÉéEe]pisode\s*\d+$',
    caseSensitive: false,
  );

  static bool _isPlaceholderEpisodeName(String name) =>
      _placeholderEpisodeName.hasMatch(name);

  /// Mention courte posée sur la vignette 16:9 (« Finale », « Reprise »,
  /// « Nouvelle série »), ou null pour un épisode ordinaire.
  String? get badgeLabel {
    return switch (episodeType) {
      'finale' => tr('Finale'),
      'premiere' when (seasonNumber ?? 0) <= 1 => tr('Nouvelle série'),
      'premiere' => tr('Reprise'),
      _ => null,
    };
  }
}

/// Série suivie (automatiquement ou manuellement) dans le calendrier.
class CalendarFollowedShow {
  final String id;
  final String title;
  final CalendarSource source;
  final double hue;
  final String? posterUrl;
  final String? nextSummary;
  final int? mediaId;
  final int? tmdbId;

  const CalendarFollowedShow({
    required this.id,
    required this.title,
    required this.source,
    required this.hue,
    this.posterUrl,
    this.nextSummary,
    this.mediaId,
    this.tmdbId,
  });

  /// Vrai lorsque le suivi vient d'une action manuelle sur la fiche.
  bool get isManual => source == CalendarSource.followed;
}
