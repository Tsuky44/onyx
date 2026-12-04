import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../playback/audio_language_gap.dart';
import '../playback/playback_session.dart';
import '../playback/skip_segments.dart';
import '../../../models/models.dart';
import '../../../services/api_client.dart';
import '../../../services/playback_preferences_storage.dart';
import '../../../l10n/tr.dart';

class EpisodeNavigationController extends ChangeNotifier {
  final ApiClient _apiClient;
  final int _episodeId;
  final VoidCallback? onAutoPlay;

  /// Called when the intro has been skipped on its own, the countdown having
  /// run out untouched.
  final VoidCallback? onAutoSkipIntro;

  EpisodeTimestamps? timestamps;
  HomeMediaItem? nextEpisode;

  /// Les langues audio de [nextEpisode], vide quand le serveur ne les connaît
  /// pas. Voir [AudioLanguageGap].
  List<String> nextEpisodeAudioLangs = const [];

  /// La question en cours : l'épisode suivant n'existe pas dans la langue
  /// qu'on suit. Elle tient l'écran comme les deux autres cartes de fin.
  AudioLanguageGap? _languageGap;
  AudioLanguageGap? get languageGap => _languageGap;
  bool get showLanguageGapCard => _languageGap != null;

  /// « Non » a été répondu, ou la carte fermée : plus rien n'enchaîne de
  /// lui-même sur cet épisode. Redemander la suite à la main repose la
  /// question — on a le droit de changer d'avis.
  bool _languageGapDeclined = false;
  bool get languageGapDeclined => _languageGapDeclined;

  /// La même question, posée au lancement : c'est l'épisode qu'on vient
  /// d'ouvrir qui n'existe pas dans la langue qu'on suit.
  AudioLanguageGap? _launchLanguageGap;
  AudioLanguageGap? get launchLanguageGap => _launchLanguageGap;
  bool get showLaunchLanguageCard => _launchLanguageGap != null;

  void askLaunchLanguage(AudioLanguageGap gap) {
    _launchLanguageGap = gap;
    notifyListeners();
  }

  void closeLaunchLanguageCard() {
    if (_launchLanguageGap == null) return;
    _launchLanguageGap = null;
    notifyListeners();
  }

  /// Set when the season that follows is missing from the server.
  ///
  /// It comes with a [nextEpisode] when that episode is the last one available:
  /// the offer is then made one episode early, so the download can run while
  /// the finale plays. See [isSeasonLookahead].
  NextSeason? nextSeason;

  /// Set when this season is not over — the episode after this one exists on
  /// TMDB but not on the server. Mutually exclusive with [nextSeason]: while a
  /// season is still airing, asking for the one after it skips episodes.
  UpcomingEpisode? upcomingEpisode;

  /// A "no thanks" only silences the card for this playback, never for good —
  /// the user may well change their mind on the next run.
  bool _nextSeasonDismissed = false;
  bool _nextSeasonForced = false;
  bool _seasonLookahead = false;
  bool _upcomingDismissed = false;
  bool _upcomingForced = false;

  bool isLoading = true;

  // Dynamic chapters parsed via backend ffprobe
  List<VideoChapter> _chapters = [];

  // The end time (in seconds) to seek to when "Skip Intro" is pressed
  int _introSkipTarget = 0;
  int get introSkipTarget => _introSkipTarget;

  /// Ce que le bouton propose de sauter tant que [showSkipIntro] est vrai.
  /// Tout le reste de l'offre — cible, compte à rebours, gel — est commun au
  /// récap et à l'intro.
  SkipSegment _skipSegment = SkipSegment.intro;
  SkipSegment get skipSegment => _skipSegment;

  List<VideoChapter> get chapters => List.unmodifiable(_chapters);

  /// Last-chapter outro heuristic: credits are often the final MKV chapter.
  static const maxLastChapterOutroSeconds = 300; // 5 minutes

  int _chapterEndSeconds(VideoChapter chapter, {int? mediaDurationSeconds}) {
    final start = chapter.startTime.floor();
    final end = chapter.endTime.ceil();
    if (end > start) return end;
    if (mediaDurationSeconds != null && mediaDurationSeconds > start) {
      return mediaDurationSeconds;
    }
    return start + 1;
  }

  int _chapterDurationSeconds(VideoChapter chapter, {int? mediaDurationSeconds}) {
    final start = chapter.startTime.floor();
    return _chapterEndSeconds(chapter, mediaDurationSeconds: mediaDurationSeconds) - start;
  }

  bool _isInShortLastChapter(int positionSeconds, {int? mediaDurationSeconds}) {
    if (_chapters.isEmpty) return false;

    final last = _chapters.last;
    if (_chapterDurationSeconds(last, mediaDurationSeconds: mediaDurationSeconds) >
        maxLastChapterOutroSeconds) {
      return false;
    }

    final start = last.startTime.floor();
    final end = _chapterEndSeconds(last, mediaDurationSeconds: mediaDurationSeconds);
    return positionSeconds >= start && positionSeconds < end;
  }

  Future<void> refreshChapters() async {
    await _loadChapters();
    notifyListeners();
  }

  /// Which intro-detection path is active for the skip button.
  String get activeSkipSource {
    if (timestamps != null && timestamps!.isPlausibleIntro()) {
      return tr('Base de données');
    }
    if (_bestIntroFromChapters() != null) return tr('Chapitres MKV');
    return tr('Aucune');
  }

  bool isIntroChapter(VideoChapter chapter) => ChapterTitles.isIntro(chapter.title);
  bool isOutroChapter(VideoChapter chapter, {int? mediaDurationSeconds}) {
    if (ChapterTitles.isOutro(chapter.title)) return true;
    if (_chapters.isEmpty || chapter.id != _chapters.last.id) return false;
    return _chapterDurationSeconds(chapter, mediaDurationSeconds: mediaDurationSeconds) <=
        maxLastChapterOutroSeconds;
  }

  bool isInsideChapter(VideoChapter chapter, int positionSeconds) {
    return positionSeconds >= chapter.startTime.floor() &&
        positionSeconds < chapter.endTime.ceil();
  }

  // UI States
  bool showSkipIntro = false;
  bool showNextEpisodeOutro = false;
  bool outroAutoPlayActive = false;
  bool outroAutoPlayFrozen = false;

  /// Whether the intro is counting down to skipping itself. Only ever true when
  /// the preference is on and the skip button just came up.
  bool introAutoSkipActive = false;

  /// Set the moment a key, a remote button or a finger is used during that
  /// countdown. Like the outro's own freeze it never thaws: someone is
  /// watching, and the intro they are watching is not one to jump over behind
  /// their back. Une souris qui bouge ne gèle pas : elle met en attente,
  /// le temps de survoler la pastille ([holdIntroAutoSkip]).
  bool introAutoSkipFrozen = false;

  /// Le pointeur est sur la pastille : le compte à rebours attend, et repart
  /// de zéro quand il s'en va.
  bool introAutoSkipHeld = false;

  /// Le délai avant l'épisode suivant. 8 s : de quoi lire le titre et
  /// atteindre « Plus tard », sans faire attendre qui veut enchaîner.
  static const int nextEpisodeCountdownSeconds = 8;

  /// Le temps passé sur « Lire dans 0 s » avant d'enchaîner : le compte
  /// arrive à zéro sous les yeux, au lieu de partir à 1.
  static const Duration nextEpisodeZeroBeat = Duration(milliseconds: 500);

  // Timer for outro auto-play
  Timer? _outroTimer;
  int _outroCountdownSeconds = nextEpisodeCountdownSeconds;
  int get outroCountdownSeconds => _outroCountdownSeconds;

  /// Plus court que l'épisode suivant : une intro dure rarement plus d'une
  /// minute, et en passer 8 s à attendre reviendrait à la regarder.
  static const int autoSkipIntroSeconds = 5;

  Timer? _introTimer;
  int _introCountdownSeconds = autoSkipIntroSeconds;
  int get introCountdownSeconds => _introCountdownSeconds;

  /// How long the running countdown lasts, for the pill that fills over it.
  /// Null when nothing is counting down, frozen included.
  Duration? get introAutoSkipCountdown =>
      introAutoSkipActive && !introAutoSkipFrozen
          ? const Duration(seconds: autoSkipIntroSeconds)
          : null;

  /// Le passage qui vient d'être sauté, seul ou par la pastille, et que la
  /// lecture n'a pas encore quitté pour de bon. Ses positions continuent
  /// d'arriver entre-temps, plusieurs secondes durant quand le saut
  /// reconstruit une session HLS, et chacune ramènerait la pastille avec un
  /// compte à rebours neuf.
  SkipSegment? _skippedSegment;

  /// La seconde où la lecture a été vue hors de [_skippedSegment].
  int? _leftSkippedAt;

  EpisodeNavigationController({
    required ApiClient apiClient,
    required int episodeId,
    EpisodeTimestamps? initialTimestamps,
    PlaybackSession? session,
    this.onAutoPlay,
    this.onAutoSkipIntro,
  })  : _apiClient = apiClient,
        _episodeId = episodeId {
    if (initialTimestamps != null) {
      timestamps = initialTimestamps;
    }
  }

  Future<void> load() async {
    isLoading = true;
    notifyListeners();

    if (timestamps != null &&
        timestamps!.hasIntro &&
        !timestamps!.isPlausibleIntro()) {
      timestamps = EpisodeTimestamps(
        introStart: 0,
        introEnd: 0,
        outroStart: timestamps!.outroStart,
        outroEnd: timestamps!.outroEnd,
      );
    }

    // 1. Load timestamps from DB (IntroDB / detection). Always refresh from the
    // API so resume-from-home (which omits intro fields) still gets skip data.
    try {
      final fromApi = await _apiClient.getEpisodeTimestamps(_episodeId);
      if (fromApi.hasIntro || fromApi.hasOutro) {
        timestamps = fromApi;
      } else if (timestamps == null ||
          (!timestamps!.hasIntro && !timestamps!.hasOutro)) {
        timestamps = fromApi;
      }
      if (timestamps != null &&
          timestamps!.hasIntro &&
          !timestamps!.isPlausibleIntro()) {
        timestamps = EpisodeTimestamps(
          introStart: 0,
          introEnd: 0,
          outroStart: timestamps!.outroStart,
          outroEnd: timestamps!.outroEnd,
        );
      }
    } catch (e) {
      debugPrint("EpisodeNav: Failed to load timestamps from API: $e");
      timestamps ??= EpisodeTimestamps(
        introStart: 0,
        introEnd: 0,
        outroStart: 0,
        outroEnd: 0,
      );
    }

    // 2. Load next episode info
    try {
      final response = await _apiClient.getNextEpisode(_episodeId);
      if (response.hasNext) {
        nextEpisode = response.episode;
        nextEpisodeAudioLangs = response.episodeAudioLangs;
      }
      nextSeason = response.nextSeason;
      upcomingEpisode = response.upcomingEpisode;
      // Offered early only while it can still be acted on: a season already
      // requested would just interrupt the finale for nothing.
      _seasonLookahead =
          nextEpisode != null && (nextSeason?.canRequest ?? false);
    } catch (e) {
      debugPrint("EpisodeNav: Failed to load next episode: $e");
    }

    // 3. Load dynamic MKV chapters from backend ffprobe (preferred, highly accurate)
    await _loadChapters();

    isLoading = false;
    notifyListeners();
  }

  Future<void> _loadChapters() async {
    try {
      final list = await _apiClient.getEpisodeChapters(_episodeId);
      if (list.isEmpty) return;
      _chapters = list..sort((a, b) => a.startTime.compareTo(b.startTime));
    } catch (e) {
      debugPrint("EpisodeNav: Error loading chapters: $e");
    }
  }

  static bool _isPlausibleIntroRange(int start, int end, {int? mediaDurationSeconds}) {
    return EpisodeTimestamps(
      introStart: start,
      introEnd: end,
      outroStart: 0,
      outroEnd: 0,
    ).isPlausibleIntro(mediaDurationSeconds: mediaDurationSeconds);
  }

  ({int start, int end})? _bestIntroFromChapters({int? mediaDurationSeconds}) =>
      _firstPlausibleChapter(ChapterTitles.isIntro,
          mediaDurationSeconds: mediaDurationSeconds);

  ({int start, int end})? _recapFromChapters({int? mediaDurationSeconds}) =>
      _firstPlausibleChapter(ChapterTitles.isRecap,
          mediaDurationSeconds: mediaDurationSeconds);

  /// Le passage à sauter sous [positionSeconds], et où il finit.
  ///
  /// Le récap vient des chapitres seulement : ni TheIntroDB ni la détection du
  /// serveur ne le rangent à part. L'intro de la base ne compte que si elle
  /// déborde du récap : une ligne qui ne couvre que lui — fusion TheIntroDB,
  /// ou chapitre « Recap » rangé comme intro avant que le serveur ne les
  /// distingue — n'a pas d'intro à offrir, et ce sont alors les chapitres qui
  /// la donnent.
  ({SkipSegment kind, int end})? _skipSegmentAt(
    int positionSeconds, {
    int? mediaDurationSeconds,
  }) {
    bool inside(({int start, int end}) r) =>
        positionSeconds >= r.start && positionSeconds < r.end;

    final (:recap, :intro) =
        _skipRanges(mediaDurationSeconds: mediaDurationSeconds);
    if (recap != null && inside(recap)) {
      return (kind: SkipSegment.recap, end: recap.end);
    }
    if (intro != null && inside(intro)) {
      return (kind: SkipSegment.intro, end: intro.end);
    }
    return null;
  }

  /// Où finissent les passages que la lecture sautera d'elle-même : seule
  /// leur pastille a une fenêtre, et l'image où chaque saut arrive s'y
  /// prépare d'avance (`SkipArrival`).
  List<int> skipTargets({int? mediaDurationSeconds}) {
    final (:recap, :intro) =
        _skipRanges(mediaDurationSeconds: mediaDurationSeconds);
    return [
      if (recap != null && PlaybackPreferencesStorage.autoSkipRecap) recap.end,
      if (intro != null && PlaybackPreferencesStorage.autoSkipIntro) intro.end,
    ];
  }

  ({({int start, int end})? recap, ({int start, int end})? intro}) _skipRanges(
      {int? mediaDurationSeconds}) {
    final recap = _recapFromChapters(mediaDurationSeconds: mediaDurationSeconds);
    final db = timestamps;
    final dbIntro = db != null &&
            db.isPlausibleIntro(mediaDurationSeconds: mediaDurationSeconds) &&
            (recap == null || db.introEnd > recap.end)
        ? (start: db.introStart, end: db.introEnd)
        : null;
    // Les chapitres du fichier d'abord, la base ne comble que leur absence.
    final intro = _bestIntroFromChapters(mediaDurationSeconds: mediaDurationSeconds) ??
        dbIntro;
    return (recap: recap, intro: intro);
  }

  ({int start, int end})? _firstPlausibleChapter(
    bool Function(String title) matches, {
    int? mediaDurationSeconds,
  }) {
    ({int start, int end})? best;
    for (final c in _chapters) {
      if (!matches(c.title)) continue;
      final start = c.startTime.floor();
      final end = c.endTime.ceil();
      if (!_isPlausibleIntroRange(start, end, mediaDurationSeconds: mediaDurationSeconds)) {
        continue;
      }
      if (best == null || start < best.start) {
        best = (start: start, end: end);
      }
    }
    return best;
  }

  /// [pictureShown] est faux tant que le flux s'ouvre derrière son cache : le
  /// lecteur rapporte déjà la seconde 0 à ce moment-là. Une intro qui ouvre
  /// l'épisode armait alors son compte à rebours pendant le chargement, et le
  /// saut partait vers un flux pas encore prêt à le recevoir — perdu, et
  /// l'intro marquée comme déjà passée. Rien ne se propose avant l'image.
  void checkPosition(
    int positionSeconds, {
    int? mediaDurationSeconds,
    bool pictureShown = true,
  }) {
    if (!pictureShown) return;
    bool inOutro = false;
    final segment = _skipSegmentAt(
      positionSeconds,
      mediaDurationSeconds: mediaDurationSeconds,
    );

    // Un chapitre de générique nommé dans le fichier prime sur la base ; sans
    // lui, c'est la base, puis l'heuristique du court dernier chapitre.
    final hasOutroChapter =
        _chapters.any((c) => ChapterTitles.isOutro(c.title));
    if (hasOutroChapter) {
      for (final c in _chapters) {
        final within = positionSeconds >= c.startTime.floor() &&
            positionSeconds < _chapterEndSeconds(c, mediaDurationSeconds: mediaDurationSeconds);
        if (within && ChapterTitles.isOutro(c.title)) {
          inOutro = true;
          break;
        }
      }
    } else if (timestamps != null && timestamps!.hasOutro) {
      inOutro = positionSeconds >= timestamps!.outroStart &&
          positionSeconds < timestamps!.outroEnd;
    } else if (_chapters.isNotEmpty) {
      if (!inOutro) {
        inOutro = _isInShortLastChapter(
          positionSeconds,
          mediaDurationSeconds: mediaDurationSeconds,
        );
      }
    }

    _noteSkippedSegment(segment?.kind, positionSeconds);

    if (segment == null) {
      if (showSkipIntro) {
        showSkipIntro = false;
        _cancelIntroAutoSkip();
        notifyListeners();
      }
    } else if (segment.kind == _skippedSegment) {
      // Already skipped, still seeking: nothing to offer.
    } else if (!showSkipIntro || segment.kind != _skipSegment) {
      // Un récap regardé jusqu'au bout débouche sur l'intro : c'est une autre
      // proposition, avec son propre réglage et son propre compte à rebours.
      _cancelIntroAutoSkip();
      showSkipIntro = true;
      _skipSegment = segment.kind;
      _introSkipTarget = segment.end;
      // The countdown starts with the button, not with the intro: the two
      // appear together, so what is on screen always says how long is left.
      _startIntroAutoSkip();
      notifyListeners();
    } else if (_introSkipTarget != segment.end) {
      // A better target for the same intro — the countdown already running
      // keeps running, it is the same offer.
      _introSkipTarget = segment.end;
      notifyListeners();
    }

    if (inOutro != showNextEpisodeOutro) {
      showNextEpisodeOutro = inOutro;
      // An end card takes the outro over when it is up: auto-advancing out of
      // a page that asks a question would answer it for the user.
      // Once either card is up it stays up until answered: an outro followed
      // by a teaser would otherwise pull it away mid-decision.
      if (inOutro && isSeasonLookahead && !_nextSeasonDismissed) {
        _nextSeasonForced = true;
      }
      if (inOutro && upcomingEpisode != null && !_upcomingDismissed) {
        _upcomingForced = true;
      }
      if (inOutro &&
          nextEpisode != null &&
          !showEndCard &&
          !_languageGapDeclined &&
          !_nextEpisodeDeferred) {
        _startOutroAutoPlay();
      } else {
        _cancelOutroAutoPlay();
      }
      notifyListeners();
    }
  }

  /// Le passage sauté est-il derrière la lecture ? Une position dehors ne le
  /// dit pas : un saut annonce sa cible avant d'y être, et les positions
  /// d'avant peuvent suivre cette annonce. Il faut que la seconde y avance.
  void _noteSkippedSegment(SkipSegment? here, int positionSeconds) {
    if (_skippedSegment == null) return;
    final leftAt = _leftSkippedAt;
    if (here == _skippedSegment) {
      _leftSkippedAt = null;
    } else if (leftAt == null || positionSeconds < leftAt) {
      _leftSkippedAt = positionSeconds;
    } else if (positionSeconds > leftAt) {
      _skippedSegment = null;
      _leftSkippedAt = null;
    }
  }

  void _markSkipped() {
    _skippedSegment = _skipSegment;
    _leftSkippedAt = null;
  }

  /// Le saut demandé n'a pas eu lieu : le passage se propose de nouveau.
  void forgetSkip() {
    _skippedSegment = null;
    _leftSkippedAt = null;
  }

  /// Retient le passage à l'épisode suivant quand il lui manque la langue
  /// qu'on suit, et lève la carte qui pose la question. Rend vrai tant que
  /// l'enchaînement ne doit pas se faire.
  ///
  /// [automatic] pour un enchaînement que personne n'a demandé — compte à
  /// rebours, fin du fichier : après un « non », il ne repose pas la question.
  bool holdForLanguageGap(AudioLanguageGap? gap, {required bool automatic}) {
    if (gap == null) return false;
    if (_languageGap != null) return true;
    if (_languageGapDeclined && automatic) return true;
    _languageGap = gap;
    _cancelOutroAutoPlay();
    notifyListeners();
    return true;
  }

  /// Range la carte sans enchaîner. Ce que ce refus vaut pour la suite de la
  /// série — attendre sa langue — est l'affaire de l'écran, pas la sienne.
  void declineLanguageGap() {
    if (_languageGap == null) return;
    _languageGap = null;
    _languageGapDeclined = true;
    notifyListeners();
  }

  /// Arms the countdown that skips the intro — or the recap — by itself. Does
  /// nothing unless that segment's preference is on: the button then simply
  /// waits to be pressed.
  void _startIntroAutoSkip() {
    if (!_autoSkipEnabled) return;
    introAutoSkipActive = true;
    introAutoSkipFrozen = false;
    introAutoSkipHeld = false;
    _runIntroCountdown();
  }

  bool get _autoSkipEnabled => switch (_skipSegment) {
        SkipSegment.recap => PlaybackPreferencesStorage.autoSkipRecap,
        SkipSegment.intro => PlaybackPreferencesStorage.autoSkipIntro,
      };

  /// Le compte à rebours de l'intro, depuis le début.
  void _runIntroCountdown() {
    _introCountdownSeconds = autoSkipIntroSeconds;
    _introTimer?.cancel();
    _introTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // Le réglage vient d'être coupé, peut-être depuis un autre appareil du
      // compte : la proposition reste, sans compte à rebours.
      if (!_autoSkipEnabled) {
        _cancelIntroAutoSkip();
        notifyListeners();
        return;
      }
      _introCountdownSeconds--;
      if (_introCountdownSeconds <= 0) {
        timer.cancel();
        introAutoSkipActive = false;
        showSkipIntro = false;
        _markSkipped();
        onAutoSkipIntro?.call();
        notifyListeners();
        return;
      }
      notifyListeners();
    });
  }

  /// Le pointeur entre sur la pastille « Passer l'intro » ([held] vrai) ou en
  /// sort. Dessus, le compte à rebours s'arrête ; dehors, il repart du début,
  /// puis l'intro se passe d'elle-même comme si rien n'était arrivé.
  void holdIntroAutoSkip(bool held) {
    if (!introAutoSkipActive || introAutoSkipFrozen) return;
    if (held == introAutoSkipHeld) return;
    introAutoSkipHeld = held;
    _introTimer?.cancel();
    _introTimer = null;
    if (!held) _runIntroCountdown();
    notifyListeners();
  }

  void _cancelIntroAutoSkip() {
    introAutoSkipActive = false;
    introAutoSkipFrozen = false;
    introAutoSkipHeld = false;
    _introTimer?.cancel();
    _introTimer = null;
    _introCountdownSeconds = autoSkipIntroSeconds;
  }

  void _startOutroAutoPlay() {
    outroAutoPlayActive = true;
    outroAutoPlayFrozen = false;
    _outroCountdownSeconds = nextEpisodeCountdownSeconds;
    _outroTimer?.cancel();
    _outroTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _outroCountdownSeconds--;
      if (_outroCountdownSeconds <= 0) {
        timer.cancel();
        _outroCountdownSeconds = 0;
        notifyListeners();
        // Un geste pendant ce battement gèle encore : il annule _outroTimer.
        _outroTimer = Timer(nextEpisodeZeroBeat, () {
          outroAutoPlayActive = false;
          onAutoPlay?.call();
          // Pas de notification : la page est déjà démontée.
        });
        return;
      }
      notifyListeners();
    });
  }

  /// True when the missing season is offered one episode early: a next episode
  /// exists, and it is the last one the server holds.
  ///
  /// Decided once, when the episode loads, so sending the request — which turns
  /// [NextSeason.canRequest] off — does not yank the card away mid-confirmation.
  bool get isSeasonLookahead => _seasonLookahead;

  /// Whether the end-of-season card should be on screen. It has no countdown
  /// and never acts on its own — requesting a season is always a deliberate tap.
  ///
  /// The upcoming-episode card wins when both could apply: the server sends one
  /// or the other, and a season still airing is not one to look past.
  bool get showNextSeasonCard =>
      (showNextEpisodeOutro || _nextSeasonForced) &&
      nextSeason != null &&
      upcomingEpisode == null &&
      (nextEpisode == null || isSeasonLookahead) &&
      !_nextSeasonDismissed;

  /// Whether the "not out yet" card should be on screen. Purely informative:
  /// there is no per-episode request to send, only a date to state.
  bool get showUpcomingEpisodeCard =>
      (showNextEpisodeOutro || _upcomingForced) &&
      upcomingEpisode != null &&
      !_upcomingDismissed;

  /// « Plus tard » a été répondu à la page de l'épisode suivant : elle ne
  /// revient pas pour cet épisode, ni son compte à rebours.
  bool _nextEpisodeDeferred = false;

  /// Whether the next-episode page should be on screen: in the credits, with
  /// an episode to go to, no end card over it, and not put away (ADR-0130).
  bool get showNextEpisodePage =>
      showNextEpisodeOutro &&
      nextEpisode != null &&
      !showEndCard &&
      !_nextEpisodeDeferred;

  /// « Plus tard » : la page se range pour de bon. Pas [cancelAutoPlay], qui
  /// ne range que jusqu'à la position suivante : toujours au générique, elle
  /// relèverait la proposition avec un compte à rebours neuf. Le bouton
  /// « Épisode suivant » du chrome reste.
  void deferNextEpisode() {
    if (_nextEpisodeDeferred) return;
    _nextEpisodeDeferred = true;
    _cancelOutroAutoPlay();
    notifyListeners();
  }

  /// Whether either end card owns the screen. Both shrink the video, suppress
  /// the chrome and hold auto-advance back, so the session asks this one thing.
  bool get showEndCard =>
      showNextSeasonCard ||
      showUpcomingEpisodeCard ||
      showLanguageGapCard ||
      showLaunchLanguageCard;

  /// Forces the card up when playback reached the very end without the outro
  /// ever being detected, so a missing chapter marker cannot swallow the offer.
  /// Returns whether the card is now on screen — false means the caller is free
  /// to move on, having been dismissed or having nothing to show.
  ///
  /// Kept separate from [showNextEpisodeOutro], which the position loop owns
  /// and rewrites on every tick.
  bool revealNextSeasonCard() {
    if (nextSeason == null || _nextSeasonDismissed) return false;
    if (upcomingEpisode != null) return false;
    if (nextEpisode != null && !isSeasonLookahead) return false;
    if (!_nextSeasonForced) {
      _nextSeasonForced = true;
      notifyListeners();
    }
    return true;
  }

  /// Same as [revealNextSeasonCard], for the episode the season still awaits.
  bool revealUpcomingEpisodeCard() {
    if (upcomingEpisode == null || _upcomingDismissed) return false;
    if (!_upcomingForced) {
      _upcomingForced = true;
      notifyListeners();
    }
    return true;
  }

  void dismissNextSeasonCard() {
    _nextSeasonDismissed = true;
    // Putting the card away mid-outro hands the outro back to the next-episode
    // pill, countdown included — the behaviour of any other episode.
    if (showNextEpisodeOutro &&
        nextEpisode != null &&
        !showEndCard &&
        !_nextEpisodeDeferred) {
      _startOutroAutoPlay();
    }
    notifyListeners();
  }

  /// « Fermer » sur la carte d'un épisode manquant. Quand un épisode plus
  /// loin attend derrière le trou, fermer veut dire « ne saute pas » : ni
  /// compte à rebours, ni page de l'épisode suivant, ni enchaînement en fin de
  /// fichier (ADR-0147). Le bouton « Épisode suivant » du chrome reste.
  void dismissUpcomingEpisodeCard() {
    _upcomingDismissed = true;
    if (nextEpisode != null) {
      _nextEpisodeDeferred = true;
      _cancelOutroAutoPlay();
    }
    notifyListeners();
  }

  /// Vrai quand on a refusé de franchir un trou : la fin du fichier quitte
  /// le lecteur au lieu d'enchaîner sur l'épisode d'après le trou.
  bool get upcomingGapDeclined =>
      _upcomingDismissed && upcomingEpisode != null && nextEpisode != null;

  /// Flips the card to its confirmed state after a request went through.
  void markNextSeasonRequested() {
    final season = nextSeason;
    if (season == null) return;
    nextSeason = season.copyWith(requestStatus: 'pending', canRequest: false);
    notifyListeners();
  }

  void _cancelOutroAutoPlay() {
    outroAutoPlayActive = false;
    outroAutoPlayFrozen = false;
    _outroTimer?.cancel();
    _outroCountdownSeconds = nextEpisodeCountdownSeconds;
  }

  /// Any sign of someone at the controls — a mouse moved, a key or a remote
  /// button pressed, the picture tapped. Both countdowns stop where they are:
  /// they exist for the viewer who has left the room, not the one watching.
  ///
  /// [pointer] : une souris qui bouge. Elle gèle l'épisode suivant, pas
  /// l'intro : sans cela, aller survoler la pastille l'aurait gelée en route.
  /// L'intro n'attend que sous le pointeur ([holdIntroAutoSkip]).
  void onUserActivity({bool pointer = false}) {
    var changed = false;

    if (outroAutoPlayActive && !outroAutoPlayFrozen && nextEpisode != null) {
      outroAutoPlayFrozen = true;
      _outroTimer?.cancel();
      changed = true;
    }

    if (!pointer && introAutoSkipActive && !introAutoSkipFrozen) {
      introAutoSkipFrozen = true;
      _introTimer?.cancel();
      _introTimer = null;
      changed = true;
    }

    if (changed) notifyListeners();
  }

  void skipIntro() {
    if (showSkipIntro) _markSkipped();
    showSkipIntro = false;
    _cancelIntroAutoSkip();
    notifyListeners();
  }

  void cancelAutoPlay() {
    _cancelOutroAutoPlay();
    showNextEpisodeOutro = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _outroTimer?.cancel();
    _introTimer?.cancel();
    super.dispose();
  }
}
