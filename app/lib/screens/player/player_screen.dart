import '../../services/playback_access.dart';
import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../theme/app_motion.dart';
import '../../utils/app_platform.dart';
import '../../utils/window_controls.dart';
import '../../widgets/global/optimistic_volume.dart';
import 'player_wheel_volume.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/home_provider.dart';
import '../../providers/library_provider.dart';
import '../../navigation/search_route_observer.dart';
import '../../services/api_client.dart';
import '../../services/device_library/device_library.dart';
import '../../services/download_manager.dart';
import '../../services/local_playback_source.dart';
import '../../services/server_reachability.dart';
import '../../services/media_details_cache.dart';
import '../../services/notices/notices.dart';
import '../../services/desktop_picture_in_picture.dart';
import '../../services/picture_in_picture.dart';
import '../../services/player_presence.dart';
import '../../services/screen_brightness_control.dart';
import '../../services/watch_party.dart';
import '../../services/watch_party_invites.dart';
import '../../widgets/global/watch_party_invite_banner.dart'
    show watchPartyInviteFailure;
import 'chrome_auto_hide.dart';
import 'display_cutouts.dart';
import 'resume_point.dart';
import 'video_display_mode.dart';
import '../../tv/nav/onyx_dpad.dart' show TvNavScope;
import '../../tv/nav/tv_back.dart';
import '../../tv/tv_mode.dart';
import '../../tv/touchpad_motion.dart';
import '../../tv/tv_touchpad.dart';
import '../../utils/poster_url.dart';
import 'hooks/use_episodes_panel.dart';
import 'hooks/use_gesture_hints.dart';
import 'hooks/use_landscape_side.dart';
import 'hooks/use_playback_handoff.dart';
import 'hooks/use_player_controller.dart';
import 'hooks/use_player_exit.dart';
import 'hooks/use_episode_navigation.dart';
import 'hooks/use_intro_skip_fade.dart';
import 'hooks/use_player_media_keys.dart';
import 'hooks/use_player_popup.dart';
import 'hooks/use_player_stats.dart';
import 'hooks/use_player_tabs.dart';
import 'hooks/use_player_watch_party.dart';
import 'hooks/use_remote_control.dart';
import 'hooks/player_cast.dart';
import 'hooks/screen_time_watch.dart';
import '../../services/remote_control_inbox.dart';
import '../../widgets/global/send_to_device_sheet.dart';
import '../remote/remote_control_screen.dart';
import 'hooks/use_player_invite.dart';
import 'hooks/use_pause_info.dart';
import 'hooks/use_window_focus.dart';
import 'widgets/desktop_pip_overlay.dart';
import 'widgets/intro_fade_veil.dart';
import 'widgets/skip_arrival_flight.dart';
import 'widgets/seek_feedback_overlay.dart';
import 'widgets/video_zoom_hint.dart';
import 'widgets/next_episode_layout.dart';
import 'widgets/next_episode_page.dart';
import 'widgets/next_season_overlay.dart';
import 'widgets/language_gap_overlay.dart';
import 'widgets/upcoming_episode_overlay.dart';
import 'widgets/onyx/onyx_chrome_theme.dart';
import 'widgets/onyx/onyx_controls_layer.dart';
import 'widgets/onyx/onyx_settings_menu.dart';
import 'widgets/onyx/onyx_tabs.dart';
import 'widgets/onyx/onyx_top_row.dart';
import 'widgets/player_popups.dart';
import 'widgets/player_tab_sheet.dart';
import 'widgets/player_tv_scale.dart';
import 'widgets/player_screen_lock.dart';
import 'widgets/player_status_panels.dart';
import 'widgets/player_tap_zones.dart';
import 'widgets/player_video_stage.dart';
import 'widgets/video_thumbnail.dart';
import 'widgets/still_watching_prompt.dart';
import 'widgets/pause_info_overlay.dart';
import 'widgets/tabs/player_chapters_tab.dart';
import 'widgets/tabs/player_episodes_tab.dart';
import 'widgets/tabs/player_info_tab.dart';
import 'widgets/tabs/player_stats_tab.dart';
import 'widgets/tabs/player_watch_party_tab.dart';
import 'widgets/watch_party_overlay.dart';
import 'widgets/player_invite_overlay.dart';
import 'playback/live_subtitles.dart';
import 'playback/native_video_framing.dart';
import 'playback/now_playing.dart';
import 'playback/playback_engine.dart';
import 'playback/resume_settle.dart';
import 'playback/relay_trigger.dart';
import 'playback/remote_seek.dart';
import 'playback/skip_segments.dart';
import 'playback/sleep_timer.dart';
import 'playback/still_watching.dart';
import 'pinch_zoom_fit.dart';
import 'player_key_routing.dart';
import 'player_media_info.dart';
import 'pause_info_content.dart';
import 'subtitle_padding.dart';
import 'player_playback_preferences.dart';
import 'player_shortcuts.dart';
import '../../desktop_window.dart';
import '../../utils/format.dart';
import '../../utils/watched_verdict.dart';
import '../../l10n/tr.dart';

// L'écran du lecteur est découpé par sujet. Ce fichier garde l'état, son
// cycle de vie et la construction de l'arbre ; les comportements sont dans
// des extensions sur cet état, une par sujet. Voir ADR-0052.
part 'player_screen_chrome.dart';
part 'player_screen_flow.dart';
part 'player_screen_overlays.dart';
part 'player_screen_pause_info.dart';
part 'player_screen_remote.dart';
part 'player_screen_remote_link.dart';
part 'player_screen_startup.dart';

class PlayerScreen extends StatefulWidget {
  final dynamic media; // Can be Media or HomeMediaItem
  final PlayerPlaybackPreferences? inheritedPreferences;
  final bool autoAdvance;
  final VideoDisplayMode? initialDisplayMode;
  final int? seasonNumber;
  final int? resumeAtSeconds;
  final bool startPaused;
  final Map<String, DateTime> relayAttempts;

  const PlayerScreen({
    super.key,
    required this.media,
    this.inheritedPreferences,
    this.autoAdvance = false,
    this.initialDisplayMode,
    this.seasonNumber,
    this.resumeAtSeconds,
    this.startPaused = false,
    this.relayAttempts = const {},
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final PlayerController _playerController;
  late final PlayerMediaInfo _info = PlayerMediaInfo(widget.media as Object,
      seasonNumber: widget.seasonNumber);
  EpisodeNavigationController? _episodeNav;
  late final EpisodesPanelController _episodesPanel;

  /// Les onglets du lecteur et leurs mesures en direct (ADR-0130).
  late final PlayerTabsController _tabs;
  late final PlayerLiveStats _stats;

  /// Le menu ouvert par un bouton rond d'un téléviseur : son bouton reste
  /// allumé tant qu'il l'est.
  OnyxMenuSection? _openMenu;
  bool _nextEpisodePageWasVisible = false;
  late final PlaybackHandoffWatch _handoff;
  late final PlayerWatchParty _party;
  late final PlayerInviteWatch _invite;
  late final PlayerRemoteControl _remoteControl;
  late final PauseInfoWatch _pauseInfo = _createPauseInfo();
  late final ScreenTimeWatch _screenTime = _createScreenTime();

  /// L'image et le son qui s'éteignent avant que l'intro ne se passe.
  late final IntroSkipFade _introFade;

  /// L'écran natif d'Apple TV, ou null là où l'interface Onyx reste seule.
  final GestureHints _hints = GestureHints();
  late final WindowFocusWatch _windowFocus =
      WindowFocusWatch(onRegained: _handlePlayerFocusChanged);
  final PinchTracker _pinch = PinchTracker();
  bool _isInitialized = false;
  bool _showControls = true;
  bool _isEpisodeTransition = false;
  Timer? _controlsTimer;
  bool _isDisposing = false;

  /// The picture has not arrived, and it has been long enough that saying
  /// nothing is worse than saying the wrong thing.
  ///
  /// A start-up that stalls used to be indistinguishable from one that is
  /// merely slow: the same spinner, forever. It is the network far more often
  /// than not — a television on the far end of the Wi-Fi, a connect that hangs
  /// where a retry would have worked — and none of that is visible from a
  /// spinner. So the wait is given a deadline and an offer to try again.
  bool _startupStalled = false;
  Timer? _startupWatchdog;

  /// True from the moment this screen starts leaving — a pop, or a jump to the
  /// next episode. The focus is on its way to another screen from here on, and
  /// this one must stop claiming it back.
  bool _isLeaving = false;
  bool _progressFlushed = false;

  /// La sortie de cet écran, une seule fois. Voir [PlayerExit].
  late final PlayerExit _exit = _createExit();

  /// Le lecteur a été quitté pendant le générique de fin, pour l'épisode
  /// suivant ou pour de bon : l'épisode compte comme vu, même sous le seuil.
  /// Voir [countsAsWatched].
  bool _leftDuringCredits = false;
  ApiClient? _apiClient;
  Timer? _relayTimer;

  /// Quand le relais peut seulement s'envisager. Voir [RelayTrigger].
  final RelayTrigger _relayTrigger = RelayTrigger();
  bool _findingRelay = false;

  /// La dernière demande de lecture ou de pause, retenue par le contrôleur et
  /// jamais relue du moteur. Voir [PlaybackIntent].
  bool get _wantsPlayback => _playerController.wantsPlay;
  String? _sourceAccountId;
  int _resumePosition = 0;

  /// Le mode d'affichage choisi, ou null tant que l'appareil décide — voir
  /// [VideoDisplayMode.defaultFor]. Null reste null d'un épisode au suivant :
  /// le téléphone qu'on tourne d'un écran à l'autre garde le sien.
  VideoDisplayMode? _chosenDisplayMode;

  VideoDisplayMode get _displayMode =>
      _chosenDisplayMode ??
      VideoDisplayMode.defaultFor(
        handheld: _handheld,
        screen: MediaQuery.sizeOf(context),
      );

  /// True while the film is playing in the system's little window, over
  /// whatever the phone is doing instead.
  ///
  /// The chrome is not drawn there — a window that size has no room for it, and
  /// nothing to tap it with — so the player renders the picture and nothing
  /// else until it comes back.
  bool _inPip = false;

  /// Même chose sur ordinateur : la fenêtre de l'app est réduite en un coin de
  /// l'écran. Le lecteur y garde l'image et [DesktopPipOverlay], pas le chrome.
  bool _inDesktopPip = false;

  /// L'écran est verrouillé contre les touchers : plus de chrome, plus de
  /// gestes, jusqu'à l'appui long sur le cadenas. Voir [PlayerScreenLock].
  bool _screenLocked = false;

  /// « Vous regardez encore ? » est à l'écran : la lecture est en pause et
  /// n'en sort que par une réponse. Voir [StillWatching].
  bool _stillWatchingAsked = false;
  final GlobalKey<PlayerScreenLockState> _screenLockKey = GlobalKey();

  /// The shape last handed to the system, as a thousandth of the aspect ratio.
  /// Kept so the arming call is made when it changes and not four times a
  /// second for the life of the film.
  int _armedShape = 0;

  /// Screen brightness override, 0.0 -> 1.0, or null on a screen whose
  /// backlight this app does not drive. Null is what keeps the left-hand bar
  /// out of the chrome everywhere except a phone or tablet.
  double? _screenBrightness;

  /// When the last side-zone seek landed; see [_handleSideZoneTap].
  DateTime? _lastSideSeekAt;
  static const _sideSeekBurstWindow = Duration(milliseconds: 1000);

  /// Playback rate cycle for the speed control.
  double _playbackRate = 1.0;
  static const _playbackRates = [0.75, 1.0, 1.25, 1.5, 2.0];

  /// Key attached to the settings button so we can anchor the popup above it.
  final GlobalKey _settingsButtonKey = GlobalKey();

  /// Key attached to the subtitles button so we can anchor the popup above it.
  final GlobalKey _subtitlesButtonKey = GlobalKey();

  /// Anchors subtitle lift to the real progress/timeline bar position.
  final GlobalKey _timelineAnchorKey = GlobalKey();

  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'player');

  /// Le volume demandé par une touche ou la molette, montré par le curseur
  /// tant que le moteur ne l'a pas rattrapé.
  ///
  /// Le volume du moteur n'est pas un flux : sans cela le curseur attendait le
  /// prochain rafraîchissement de l'écran pour bouger, et deux crans de molette
  /// rapprochés repartaient tous deux de l'ancienne valeur.
  final OptimisticVolume _volumeShown = OptimisticVolume();

  /// The control the remote is handed when it enters the control bar.
  ///
  /// Play/pause is the button a hand reaches for first, and on a chrome laid
  /// out like a control bar every other button is one or two presses from it.
  /// Traversal order would otherwise decide, and traversal order picks
  /// whatever happens to be first in the tree.
  final FocusNode _playPauseFocusNode =
      FocusNode(debugLabel: 'player-play-pause');

  /// The scrubber — where the remote lands when it came in seeking.
  ///
  /// Left and right with the HUD down seek straight away, and
  /// put the outline on the bar so the next press goes on seeking from it with
  /// the screen saying so. OK on the bar itself toggles playback.
  final FocusNode _progressFocusNode = FocusNode(debugLabel: 'player-progress');

  /// Which control the remote is handed the next time the HUD comes up: the
  /// scrubber when it arrived with a seek, play/pause otherwise.
  _RemoteEntry _remoteEntry = _RemoteEntry.playPause;

  /// Where a run of remote seeks is heading, before it is committed — see
  /// [RemoteSeek].
  late final RemoteSeek _remoteSeek = RemoteSeek(onCommit: (target) {
    if (!mounted || _isDisposing) return;
    _seekTo(target);
    _safeSetState(() {});
  });

  /// Les menus ouverts par-dessus le lecteur. Voir [PlayerPopupHost].
  late final PlayerPopupHost _popups = PlayerPopupHost(
    isActive: () => !_isDisposing && mounted,
    onDismissed: (origin) => _handlePopupDismissed(origin),
  );

  /// Whether this screen may take over the device's orientation and system
  /// bars for the duration of a playback.
  ///
  /// A phone, yes: a film is landscape and the phone is not. A television,
  /// never — it cannot rotate, and the portrait request this screen used to
  /// issue on the way out handed the app back to the shell in a portrait-shaped
  /// window. That is the "it comes back in phone mode" after leaving a film:
  /// the bottom tab bar, the narrow layout, on a 16:9 screen. It also has no
  /// system bars for immersive mode to hide.
  static bool get _ownsDeviceOrientation =>
      AppPlatform.isMobile && !TvMode.isTv;

  /// Paysage forcé et retournement suivi à l'accéléromètre, sur un téléphone.
  PlayerLandscapeLock? _landscapeLock;

  EdgeInsets? _lastSubtitlePadding;

  // Store the listener so we can properly remove it in dispose
  VoidCallback? _episodeNavListener;
  late final PlayerMediaKeysBinding _mediaKeys;
  int _lastMediaSessionSyncPos = -1;
  bool? _lastMediaSessionPlaying;

  /// Throttles timeline/control rebuilds driven by mpv position ticks (~30/s).
  DateTime? _lastPositionUiRefresh;
  static const _positionUiRefreshInterval = Duration(milliseconds: 250);

  /// Mouse moved over the video: see [_handlePointerHover].
  static const Duration _hoverRearmInterval = Duration(milliseconds: 200);
  DateTime? _lastHoverRearm;

  String? _mediaLogoUrl;
  bool _requestingNextSeason = false;

  /// La question « continuer ou attendre ? » ne se pose qu'une fois par
  /// lancement. Voir [_askLaunchLanguage].
  bool _launchLanguageAsked = false;

  /// How big the fixed chrome is drawn.
  ///
  /// The same widget at the same width reads slightly larger on an iPhone than
  /// on an Android phone, so it is trimmed there. Only what is drawn: the
  /// targets stay the size of a finger.
  static const double _iosChromeScale = 0.9;

  double get _chromeScale => AppPlatform.isIOS ? _iosChromeScale : 1;

  /// `setState`, pour les extensions de cet état qui ne peuvent pas
  /// l'appeler elles-mêmes (le membre est protégé).
  void _update(VoidCallback fn) => setState(fn);

  void _safeSetState(VoidCallback fn) {
    if (_isDisposing || !mounted) return;
    try {
      setState(fn);
    } on Object {
      // Widget disposed between check and call
    }
  }

  void _rebuild() => _safeSetState(() {});

  @override
  void initState() {
    super.initState();
    PlayerPresence.enter();
    TvTouchpad.addMoveListener(_handleTouchpadMove);
    _showControls = !widget.autoAdvance;
    _chosenDisplayMode = widget.initialDisplayMode;
    if (_ownsDeviceOrientation) {
      _landscapeLock = PlayerLandscapeLock(
        isSuspended: () => PictureInPicture.active.value,
      )..start();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    if (AppPlatform.isWindows) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        showDesktopCaption.value = false;
      });
    }
    unawaited(_loadScreenBrightness());
    PictureInPicture.active.addListener(_handlePictureInPictureChanged);
    PictureInPicture.closed.addListener(_handlePictureInPictureClosed);
    DesktopPictureInPicture.active
        .addListener(_handleDesktopPictureInPictureChanged);
    _keyboardFocusNode.addListener(_handlePlayerFocusChanged);
    _windowFocus.attach();
    _hints.addListener(_rebuild);
    SleepTimer.instance.retain();
    StillWatching.instance.retain();
    SleepTimer.instance.addListener(_applySleepTimer);
    _playerController = PlayerController(wantsPlay: !widget.startPaused);
    _introFade = IntroSkipFade(
      setGain: (gain) => _playerController.session.setGain(gain),
      position: () => _playerController.position,
      mayFade: () =>
          mounted &&
          !_isDisposing &&
          !_isLeaving &&
          _wantsPlayback &&
          !_inPip &&
          !_inDesktopPip &&
          !MediaQuery.disableAnimationsOf(context),
      hasArrival: (target) =>
          _playerController.timelinePreviews?.arrival
              ?.canFlyTo(target.inSeconds) ??
          false,
      waiting: () => _engineWaits,
    );
    // L'anneau se cache derrière un saut couvert : l'écran doit se redessiner
    // quand le fondu rend l'image, même sur un film qui ne repart pas.
    _introFade.veil.addListener(_rebuild);
    _introFade.arrival.addListener(_rebuild);
    _party = PlayerWatchParty(
      controller: _playerController,
      api: () => _apiClient,
      // Une installation sans carnet de comptes n'a pas d'identifiant : la
      // séance n'en dépend pas.
      accountKey: () => _sourceAccountId ?? WatchPartySession.defaultAccountKey,
      mediaId: () => _info.media.id,
      isGone: () => _isLeaving || _isDisposing || !mounted,
      playbackRate: () => _playbackRate,
      openMedia: (media, {required resumeAtSeconds, required startPaused}) =>
          _navigateToEpisode(
        media,
        fromParty: true,
        resumeAtSeconds: resumeAtSeconds,
        startPaused: startPaused,
      ),
    )
      ..addListener(_rebuild)
      ..listen();
    _invite = PlayerInviteWatch(
      join: (invite) async {
        final inbox = WatchPartyInviteInbox.instance;
        if (inbox != null) await _party.joinInvite(invite, inbox);
      },
      isGone: () => _isLeaving || _isDisposing || !mounted,
      restoreFocus: _restoreFocusAfterInvite,
      showFailure: (e) => _party.showNotice(watchPartyInviteFailure(e)),
    )
      ..addListener(_rebuild)
      ..listen();
    _handoff = PlaybackHandoffWatch(
      api: () => _apiClient,
      controller: _playerController,
      inParty: () => _party.party != null,
      isLeaving: () => _isLeaving || !mounted,
      pause: _pauseByChoice,
      resume: _playerController.play,
      leave: _leavePlayer,
    )..addListener(_rebuild);
    _remoteControl = _createRemoteControl();
    _episodesPanel = EpisodesPanelController(
      api: () => _apiClient,
      currentSeasonId: _info.seasonId,
      currentShowId: _info.showId,
      currentEpisodeId: _info.media.id,
    )..addListener(_rebuild);
    _tabs = PlayerTabsController(
      episodes: _episodesPanel,
      showTitle: () => _info.showTitle,
      onOpenChanged: _handleTabsOpenChanged,
    )..addListener(_rebuild);
    _stats = PlayerLiveStats.of(
      _playerController,
      filePath: _info.media.filePath,
    );
    _mediaKeys = _newMediaKeys();
    _init().catchError((Object error) {
      debugPrint(
          'Player initialization failed: ${redactPlaybackDiagnostic(error)}');
      _safeSetState(() => _startupStalled = true);
    });
  }

  @override
  void dispose() {
    _isDisposing = true;
    PlayerPresence.leave();
    TvTouchpad.removeMoveListener(_handleTouchpadMove);
    // A menu belongs to the app's overlay, not to this route: left open, it
    // would still be on screen after the player is gone.
    _popups.dispose();
    unawaited(_mediaKeys.detach());
    // Disarmed on the way out: the little window is for a film that is playing,
    // and leaving it armed would put the library in a corner of the home
    // screen.
    PictureInPicture.active.removeListener(_handlePictureInPictureChanged);
    PictureInPicture.closed.removeListener(_handlePictureInPictureClosed);
    unawaited(PictureInPicture.disarm());
    // La fenêtre rendue telle qu'elle était : le reste de l'app n'a pas été
    // pensé pour vivre dans un coin de l'écran.
    DesktopPictureInPicture.active
        .removeListener(_handleDesktopPictureInPictureChanged);
    unawaited(DesktopPictureInPicture.exit());
    _keyboardFocusNode.removeListener(_handlePlayerFocusChanged);
    _windowFocus.dispose();
    SleepTimer.instance.removeListener(_applySleepTimer);
    SleepTimer.instance.release();
    StillWatching.instance.release();
    _party.dispose();
    _invite.dispose();
    _remoteControl.dispose();
    _keyboardFocusNode.dispose();
    _playPauseFocusNode.dispose();
    _progressFocusNode.dispose();
    _controlsTimer?.cancel();
    _startupWatchdog?.cancel();
    _relayTimer?.cancel();
    _handoff.dispose();
    _screenTime.dispose();
    _pauseInfo.dispose();
    _hints.dispose();
    _tabs.dispose();
    _stats.dispose();
    _episodesPanel.dispose();
    _remoteSeek.dispose();
    if (!_progressFlushed && _apiClient != null) {
      unawaited(_syncProgressOnExit());
    }
    if (AppPlatform.isWindows) {
      if (!_isEpisodeTransition) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          showDesktopCaption.value = true;
        });
      }
    }
    _landscapeLock?.dispose();
    if (!_isEpisodeTransition && _ownsDeviceOrientation) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    // Not between two episodes: the next screen is already built and holding
    // the same override, and dropping it here would flash the panel back to
    // the system brightness in the middle of a series.
    if (!_isEpisodeTransition) {
      unawaited(ScreenBrightnessControl.release());
    }
    if (_episodeNav != null && _episodeNavListener != null) {
      _episodeNav!.removeListener(_episodeNavListener!);
    }
    _episodeNav?.dispose();
    // Avant le moteur : c'est à lui qu'il rend le son.
    _introFade.veil.removeListener(_rebuild);
    _introFade.arrival.removeListener(_rebuild);
    _introFade.dispose();
    _playerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isTv = TvScope.of(context);
    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handlePlayerKeyEvent,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          await _handleBack();
        },
        child: Scaffold(
          backgroundColor:
              AppPlatform.isTizen ? Colors.transparent : Colors.black,
          body: Listener(
            onPointerSignal: _handlePointerSignal,
            child: MouseRegion(
              cursor: _shouldHideCursor
                  ? SystemMouseCursors.none
                  : MouseCursor.defer,
              onHover: (event) => _handlePointerHover(),
              child: Stack(
                children: [
                  PlayerVideoStage(
                    scale: _videoScale,
                    thumbnail: _videoThumbnail(isTv),
                    // Le widget de rendu appartient au moteur : mpv
                    // dessine dans une texture, ExoPlayer dans une
                    // SurfaceView composée par le plan vidéo de l'écran.
                    //
                    // Retiré dès qu'on s'en va. Une SurfaceView est une
                    // couche du système : Flutter ne peut pas l'emmener
                    // dans son animation de sortie, et elle y restait
                    // figée sur sa dernière image pendant que le reste
                    // glissait. Du noir s'anime, lui.
                    child: _isLeaving
                        ? const ColoredBox(color: Colors.black)
                        // Les sous-titres d'une session HLS sont peints
                        // ici, pour tous les moteurs — voir ADR-0031.
                        : LiveSubtitleLayer(
                            feed: _playerController.liveSubtitles,
                            child: _playerController.session.buildSurface(
                              fit: _displayMode.fit,
                              aspectRatio: _playerController.videoAspectRatio,
                              activeArea:
                                  _playerController.mediaTracks?.activeArea,
                            ),
                          ),
                  ),
                  // Everything above the picture, and only when there is room
                  // for it.
                  //
                  // In the system's little window there is none: no chrome, no
                  // gestures, no overlays — the picture and the sound, which is
                  // what the window is for. Written as one spread rather than a
                  // separate tree so the video widget keeps its place in the
                  // list: rebuilding it there would tear down the platform view
                  // and re-attach the surface, which is a blink in the corner of
                  // the home screen for nothing.
                  if (!_inPip && !_inDesktopPip) ...[
                    // Juste au-dessus de l'image et de ses sous-titres, sous
                    // la pastille « Passer l'intro » qui reste nette.
                    Positioned.fill(child: IntroFadeVeil(fade: _introFade)),
                    // Dimming scrim for a session rebuild. It sits here — directly
                    // above the video and BELOW the controls — so it veils the
                    // stale frame without also greying out the buttons the user
                    // needs while loading. The spinner itself stays at the top of
                    // the stack.
                    if (_playerController.isSwitchingQuality)
                      const Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(color: Colors.black54),
                        ),
                      ),
                    // Start-up cover. Same place as the scrim above — over the
                    // video, under the controls — so the back button and the title
                    // stay usable while the stream opens.
                    //
                    // It is held until the decoder has produced a frame of *this*
                    // media, not until startPlayback() returns. The engine texture
                    // is pooled and still shows the previous title until then, and
                    // between the two the picture was either that stale frame or
                    // black with nothing on it.
                    if (!_playerController.hasFirstFrame)
                      const Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(color: Colors.black),
                        ),
                      ),
                    Positioned.fill(
                      child: PlayerTapZones(
                        // Only where two fingers can reach the picture: a
                        // television is driven by a remote and a desktop by a
                        // mouse, and neither can produce this gesture.
                        pinch: _handheld ? _pinch : null,
                        onPinchZoom: _applyPinchZoom,
                        doubleTapTogglesFullscreen: _doubleTapTogglesFullscreen,
                        onDoubleTapFullscreen: _handleDoubleTapFullscreen,
                        onDoubleTapSeek: _handleDoubleTapSeek,
                        onSideTap: _handleSideZoneTap,
                        onCenterTap: () =>
                            _handleVideoTap(togglePlayback: true),
                        onWindowDrag:
                            _windowDragEnabled ? _startWindowDrag : null,
                      ),
                    ),
                    if (_hints.seekMounted)
                      Positioned.fill(
                        child: SeekFeedbackOverlay(
                          forward: _hints.seekForward,
                          seconds: _hints.seekSeconds,
                          pulse: _hints.seekPulse,
                          visible: _hints.seekVisible,
                        ),
                      ),
                    if (_hints.zoomMounted)
                      Positioned.fill(
                        child: VideoZoomHint(
                          mode: _hints.zoomMode,
                          visible: _hints.zoomVisible,
                        ),
                      ),
                    PlayerTvScale.layer(isTv: isTv, child: _buildChrome(isTv)),
                    if (_buildPauseInfo(isTv) case final pauseInfo?) pauseInfo,
                    ..._buildOverChrome(isTv),
                    // Past the start-up deadline the wait stops being a spinner
                    // and starts being a question, which does take input — there
                    // is a button on it. The spinner itself is posed once, below.
                    // La même question pour une lecture figée après sa
                    // première image que rien n'a relancée (`PlaybackRescue`),
                    // au lieu d'un anneau sans fin puis d'un écran noir.
                    if (_playerController.hasFirstFrame
                        ? _playerController.rescueExhausted
                        : _startupStalled)
                      Positioned.fill(
                        child: StalledStartup(
                          failure: _playerController.hasFirstFrame
                              ? _playerController.rescueFailure
                              : _playerController.startupFailure,
                          onRetry: _retryPlayback,
                          onBack: _leavePlayer,
                        ),
                      ),
                    // Les fenêtres de question sont à l'échelle du lecteur, comme
                    // le chrome : voir [PlayerTvScale].
                    if (_handoff.handedOffTo != null)
                      PlayerTvScale.layer(
                        isTv: isTv,
                        child: Positioned.fill(
                          child: PlayingElsewhere(
                            deviceName: _handoff.handedOffTo!,
                            busy: _handoff.resumingHere,
                            onResume: _handoff.resumeHere,
                            onBack: _leavePlayer,
                          ),
                        ),
                      ),
                    // Une seule fois : posé aussi pour le tampon, l'anneau était
                    // là deux fois au démarrage, deux têtes décalées. Toujours
                    // posé : c'est lui qui s'efface quand l'attente cesse
                    // (`_awaitingPicture`, dans `_buildLoadingRing`).
                    _buildLoadingRing(isTv),
                    // L'image d'arrivée d'un saut d'intro, sortie de la
                    // pastille : au-dessus du chrome et de l'anneau, le temps
                    // que la lecture se pose dessous.
                    Positioned.fill(child: _buildSkipArrival()),
                    if (_stillWatchingAsked)
                      PlayerTvScale.layer(
                        isTv: isTv,
                        child: Positioned.fill(
                          child: StillWatchingPrompt(
                            onContinue: _confirmStillWatching,
                            onLeave: _leavePlayer,
                          ),
                        ),
                      ),
                    // En dernier, donc au-dessus de tout : rien de ce qui précède
                    // ne doit pouvoir prendre un doigt tant que l'écran est
                    // verrouillé.
                    if (_screenLocked)
                      Positioned.fill(
                        child: PlayerScreenLock(
                          key: _screenLockKey,
                          onUnlock: _unlockScreen,
                        ),
                      ),
                  ],
                  // Dans la petite fenêtre d'ordinateur : l'image reste
                  // cliquable (pause, retour, déplacement), sans le chrome.
                  if (_inDesktopPip)
                    Positioned.fill(
                      child: DesktopPipOverlay(
                        playing: _playerController.wantsPlay,
                        onTogglePlayback: _togglePlayPause,
                        onSeek: _seekRelative,
                        onRestore: () =>
                            unawaited(DesktopPictureInPicture.exit()),
                        onDrag: _startWindowDrag,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the remote lands when the player's HUD comes up.
enum _RemoteEntry { playPause, scrubber }
