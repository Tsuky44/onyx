part of 'player_screen.dart';

/// Ce qui s'affiche par-dessus l'image : le chrome et son compte à rebours,
/// les gestes sur l'image, les menus, la petite fenêtre du système.
extension _PlayerChrome on _PlayerScreenState {
  bool _needsPositionUiRefresh() => _showControls || _tabs.isOpen;

  void _refreshPositionUi({bool force = false}) {
    if (!_needsPositionUiRefresh()) return;

    final now = DateTime.now();
    if (!force &&
        _lastPositionUiRefresh != null &&
        now.difference(_lastPositionUiRefresh!) <
            _PlayerScreenState._positionUiRefreshInterval) {
      return;
    }
    _lastPositionUiRefresh = now;
    _safeSetState(() {});
  }

  /// Hands the system the shape of the film, so it knows what the little
  /// window should look like before the user asks for it.
  ///
  /// Android only lets the window be created at the instant the user leaves —
  /// there is no asking afterwards — so the shape goes over in advance and is
  /// refreshed only when it actually changes.
  void _syncPictureInPicture() {
    if (!PictureInPicture.supported || _isDisposing || _isLeaving) return;
    final aspect = _playerController.videoAspectRatio;
    if (aspect <= 0) return;
    final shape = (aspect * 1000).round();
    if (shape == _armedShape) return;
    _armedShape = shape;
    unawaited(PictureInPicture.arm(width: shape, height: 1000));
  }

  void _handlePictureInPictureChanged() {
    final inPip = PictureInPicture.active.value;
    if (!mounted || _inPip == inPip) return;
    // A menu open when the window shrinks would be most of the window. Le
    // volet des onglets aussi : au retour, le lecteur est dans son état de
    // repos.
    if (inPip) {
      _popups.dismissTop();
      _tabs.close();
      _controlsTimer?.cancel();
      _introFade.interrupt();
    }
    _safeSetState(() {
      _inPip = inPip;
      if (inPip) _showControls = false;
    });
  }

  /// The window was closed rather than restored.
  ///
  /// Pause rather than leave: the activity is already on its way out, and
  /// navigating from under it would be a route change nobody is there to see.
  /// What matters is that a film with nowhere left to play stops playing.
  void _handlePictureInPictureClosed() {
    if (!mounted || !_playerController.wantsPlay) return;
    _playerController.pause();
  }

  void _scheduleSubtitlePaddingSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncSubtitlePadding();
    });
  }

  void _syncSubtitlePadding() {
    if (!mounted || !_isInitialized) return;

    final screenSize = MediaQuery.sizeOf(context);
    final measuredTop = _measureTimelineTop();
    final padding = SubtitlePaddingCalculator.resolve(
      controlsVisible: _showControls,
      screenSize: screenSize,
      measuredTimelineTopDy: measuredTop,
    );

    if (padding == _lastSubtitlePadding) return;
    _lastSubtitlePadding = padding;

    _playerController.session.setSubtitlePadding(
      padding,
      duration: const Duration(milliseconds: 200),
    );
    _playerController.liveSubtitles.setPadding(
      padding,
      duration: const Duration(milliseconds: 200),
    );

    // Timeline may not be laid out on the first frame after controls appear.
    if (_showControls && measuredTop == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncSubtitlePadding();
      });
    }
  }

  double? _measureTimelineTop() {
    if (!_showControls) return null;

    final box =
        _timelineAnchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;

    return box.localToGlobal(Offset.zero).dy;
  }

  Future<void> _syncMediaSession({bool force = false}) async {
    if (!_isInitialized || _isDisposing) return;

    final positionSeconds = _playerController.position.inSeconds;
    final playing = _playerController.wantsPlay;
    if (!force &&
        _lastMediaSessionPlaying == playing &&
        _lastMediaSessionSyncPos >= 0 &&
        (positionSeconds - _lastMediaSessionSyncPos).abs() < 15) {
      return;
    }

    _lastMediaSessionSyncPos = positionSeconds;
    _lastMediaSessionPlaying = playing;

    await _mediaKeys.syncSession(
      title: _info.playerTitle,
      durationSeconds: _playerController.duration.inSeconds,
      positionSeconds: positionSeconds,
      playing: playing,
    );
  }

  void _toggleControls() {
    _update(() {
      // La barre seule appelle le reste du chrome avant de se ranger.
      _showControls = !_showControls || _keySeek.timelineOnly;
      _keySeek.timelineOnly = false;
    });
    if (_showControls) {
      _refreshPositionUi(force: true);
      _scheduleSubtitlePaddingSync();
      _hideControlsWithDelay();
    }
  }

  void _handleVideoTap({bool togglePlayback = false}) {
    _keyboardFocusNode.requestFocus();
    // A finger on the picture counts as being there, exactly like a mouse move:
    // no countdown gets to act on a player someone is holding.
    _noteUserActivity();

    // Touch: one rule for all three zones, so the middle of the screen is not
    // a different player from its edges — and that rule is only ever about the
    // chrome. A tap shows it or puts it away; play and pause belong to the
    // button, which is a target the user aimed at. On a phone the film is
    // watched with the screen in reach of a hand that is also holding it, and
    // every stray touch stopping it — a thumb steadying the phone, a finger
    // reaching for the controls — is a pause nobody asked for.
    if (_handheld) {
      _toggleControls();
      return;
    }

    // Sous une souris, le volet des onglets reste ouvert tant qu'on ne le
    // referme pas : un clic sur l'image le fait, avant de toucher à la
    // lecture.
    if (_pointerCarriesTabs && _tabs.isOpen) {
      _tabs.close();
      return;
    }

    if (togglePlayback) {
      _togglePlayPause();
      _showControlsTransient();
      return;
    }
    _toggleControls();
  }

  /// A screen held in a hand: a phone or a tablet, and not a television.
  ///
  /// Three things turn on it — how a tap is read, whether a pinch can happen at
  /// all, and what "original" framing means — because all three are answers to
  /// the same fact: the screen is small, close, and touched. A remote drives
  /// the chrome with its own keys and never produces a tap.
  ///
  /// Un navigateur piloté au doigt en est un aussi (ADR-0139) : même écran,
  /// même main, il lui manque seulement la luminosité et les touches de
  /// volume que la page ne pilote pas.
  bool get _handheld =>
      (AppPlatform.isMobile || AppPlatform.isTouchBrowser) && !TvMode.isTv;

  /// Le chrome d'une souris porte les onglets sous sa barre, avec leur volet,
  /// quand la fenêtre en a la place ; sinon un bouton ouvre la feuille du bas.
  bool get _pointerCarriesTabs =>
      !_handheld &&
      !TvMode.isTv &&
      OnyxChromeTheme.pointerCarriesTabs(MediaQuery.sizeOf(context));

  /// Les onglets sont dans le chrome (un téléviseur, une grande fenêtre) :
  /// l'écran ne pose pas la feuille du bas.
  bool get _chromeCarriesTabs => TvMode.isTv || _pointerCarriesTabs;

  /// A window to move: see [_startWindowDrag].
  bool get _windowDragEnabled => AppPlatform.isDesktop;

  /// A double-click anywhere on the picture opens and closes full screen,
  /// instead of moving the film ten seconds.
  ///
  /// Only where there is a window to enlarge. On that kind of screen the
  /// double-click already means "take the whole display" in every other
  /// player, and the ±10 s jump has buttons a pointer can aim at. A thumb
  /// cannot aim, which is why a touchscreen keeps the double-tap that seeks:
  /// there the side zones *are* the buttons.
  bool get _doubleTapTogglesFullscreen => AppPlatform.isDesktop;

  /// Reads the brightness the screen is already on, so the bar opens where the
  /// user left it instead of jumping on first touch.
  Future<void> _loadScreenBrightness() async {
    final value = await ScreenBrightnessControl.current();
    if (value == null || !mounted || _isDisposing) return;
    _update(() => _screenBrightness = value);
  }

  void _setScreenBrightness(double value) {
    _update(() => _screenBrightness = value.clamp(0.0, 1.0));
    unawaited(ScreenBrightnessControl.set(value));
  }

  void _hideControlsWithDelay() {
    _controlsTimer?.cancel();
    // La barre seule ne répond qu'à une flèche : elle part plus tôt.
    final delay = Duration(seconds: _keySeek.timelineOnly ? 2 : 4);
    _controlsTimer = Timer(delay, () {
      if (_isDisposing) return;
      if (!mounted) return;
      if (!chromeMayAutoHide(
        isPlaying: _playerController.wantsPlay,
        isDraggingSlider: _playerController.isDraggingSlider,
        // Un volet d'onglets ouvert tient le chrome comme un menu : on y lit
        // un résumé, un code de séance, des mesures.
        menuOpen: _popups.isOpen || _tabs.isOpen,
      )) {
        return;
      }
      // The remote has been parked on a button for the whole countdown. The
      // bar goes — but the focus has to leave with it, or the next arrow press
      // lands on a control nobody can see and the player stops answering its
      // own keys. This used to re-arm the timer instead, which meant a chrome
      // the remote had touched once never went away again.
      if (_remoteBrowsingControls) {
        _leaveControlBar();
        return;
      }
      if (_showControls) {
        _update(() => _showControls = false);
      }
    });
  }

  /// Le chrome reste affiché tant qu'un doigt le tient (barre de lecture,
  /// luminosité), puis son compte à rebours repart au relâché.
  void _holdChromeWhile(bool holding) {
    if (holding) {
      _controlsTimer?.cancel();
      _introFade.interrupt();
      _keySeek.timelineOnly = false;
      _safeSetState(() => _showControls = true);
    } else {
      _hideControlsWithDelay();
    }
  }

  /// Mouse moved over the video.
  ///
  /// Hover fires on every pointer sample — 60 to 120 times a second — and
  /// [_showControlsTransient] rebuilds the whole player tree, refreshes the
  /// timeline and re-measures the subtitle padding. Paying that per sample made
  /// the chrome stutter under the very gesture meant to summon it. When the
  /// chrome is already up there is nothing to show, so re-arming the countdown
  /// is the entire job.
  ///
  /// Et ce travail-là est lui-même espacé. Une souris de jeu rapporte jusqu'à
  /// mille positions par seconde : réarmer à chaque échantillon détruisait et
  /// reconstruisait mille `Timer` par seconde de mouvement, au-dessus d'une
  /// image 4K. Le compte à rebours dure quatre secondes — le décaler de deux
  /// dixièmes ne se voit pas, et c'est tout ce que coûte ce filtre.
  void _handlePointerHover() {
    _noteUserActivity(pointer: true);
    if (_showControls && !_keySeek.timelineOnly) {
      final now = DateTime.now();
      final last = _lastHoverRearm;
      if (last != null &&
          now.difference(last) < _PlayerScreenState._hoverRearmInterval) {
        return;
      }
      _lastHoverRearm = now;
      _hideControlsWithDelay();
      return;
    }
    _lastHoverRearm = DateTime.now();
    _showControlsTransient(pointer: true);
  }

  /// Whether one of the end-of-episode pages — the season request or the
  /// episode this season still awaits — currently owns the screen.
  bool get _endCardVisible => _episodeNav?.showEndCard ?? false;

  /// How much of the screen the video keeps. It gives way to an end card
  /// without ever being hidden: the credits stay visible and playing. Devant
  /// l'épisode suivant, elle se range autrement : voir [_videoThumbnail].
  double get _videoScale => _endCardVisible ? 0.34 : 1.0;

  /// [timelineOnly] : une flèche a déplacé la lecture, la barre suffit. Un
  /// chrome déjà entier le reste : rien ne disparaît sous une flèche.
  void _showControlsTransient({
    bool byUser = true,
    bool pointer = false,
    bool timelineOnly = false,
  }) {
    // Nearly everything that raises the chrome does so because someone asked
    // for it — a seek, the volume, the remote entering the control bar. A
    // countdown started for an empty room has no business surviving that.
    //
    // [byUser] is false for the few times the player raises it on its own.
    // The first frame is one, and it used to count: an intro that opens the
    // episode had its countdown frozen before anyone could see it run, so the
    // intro never skipped itself.
    if (byUser) _noteUserActivity(pointer: pointer);
    // The end card owns the screen: waking the HUD on every mouse move would
    // stack a progress bar and a play button over it.
    if (_pageOverImage || _stillWatchingAsked) return;
    _keySeek.timelineOnly =
        timelineOnly && (!_showControls || _keySeek.timelineOnly);
    _update(() => _showControls = true);
    _refreshPositionUi(force: true);
    _scheduleSubtitlePaddingSync();
    _hideControlsWithDelay();
    // Every route that raises the chrome goes through here, so this is the one
    // place the television invariant has to hold.
    _ensureRemoteInChrome();
  }

  /// Whether the player chrome — timeline, transport, top-right menus — may be
  /// on screen. Single decision point so nothing slips through while an end
  /// card is up; only the back button survives it.
  bool get _controlsVisible =>
      _showControls &&
      !_pageOverImage &&
      !_screenLocked &&
      !_stillWatchingAsked;

  void _lockScreen() {
    _controlsTimer?.cancel();
    _popups.dismissTop();
    _update(() {
      _screenLocked = true;
      _showControls = false;
    });
  }

  void _unlockScreen() {
    if (!mounted || _isDisposing) return;
    _update(() => _screenLocked = false);
    // Celui qui vient de déverrouiller veut les commandes.
    _showControlsTransient();
  }

  /// Hide the cursor while controls are hidden during playback.
  /// Never on an end card, which has buttons to aim at.
  bool get _shouldHideCursor =>
      (!_showControls || _keySeek.timelineOnly) &&
      !_pageOverImage &&
      _playerController.wantsPlay &&
      // Never during start-up. `wantsPlay` is true as soon as play() is issued,
      // which on a slow open is seconds before there is any picture — hiding
      // the pointer over a black screen looks like the app froze.
      _playerController.hasFirstFrame &&
      !_playerController.isDraggingSlider;

  void _updateDisplayMode(VideoDisplayMode mode) {
    // La surface est reconstruite avec le nouveau cadrage ; chaque moteur
    // l'applique à sa façon — Flutter met une texture à l'échelle, la vue
    // native se redimensionne elle-même.
    _update(() => _chosenDisplayMode = mode);
  }

  /// Pinch-to-zoom, the gesture people expect on a phone: spreading two
  /// fingers takes one more band of black away, pinching them back gives one
  /// back — a step along [VideoDisplayMode].
  ///
  /// Sur le pavé tactile d'un ordinateur, le geste va d'un coup au bout : voir
  /// [PinchZoom.furthest].
  void _applyPinchZoom(PinchZoom zoom) {
    final next = _handheld ? zoom.apply(_displayMode) : zoom.furthest;
    if (next != _displayMode) _updateDisplayMode(next);
    // Shown even when the fit does not change, so pinching a picture that
    // already fills the screen answers instead of doing nothing at all.
    _hints.showZoom(next);
  }

  /// A double-tap on one of the side zones: move the film, and say so.
  ///
  /// Separate from [_seekRelative] because the two have different audiences.
  /// The ±10 buttons and the media keys are already visible causes with a
  /// visible chrome to read the result off; a double-tap has neither, and is
  /// the only seek that can arrive several times in a second.
  void _handleDoubleTapSeek(int seconds) {
    _lastSideSeekAt = DateTime.now();
    _seekRelative(seconds);
    _hints.showSeek(seconds);
  }

  /// A double-click on the picture, on a desktop: full screen on, full screen
  /// off — see [_doubleTapTogglesFullscreen].
  ///
  /// The focus request is the same one every tap path makes: the keyboard
  /// shortcuts are on this screen's focus node, and a click that leaves it
  /// behind would take space and arrows with it.
  void _handleDoubleTapFullscreen() {
    _keyboardFocusNode.requestFocus();
    unawaited(_toggleFullscreen());
  }

  /// A single tap on a side zone: the same as a tap in the middle, so play and
  /// pause do not depend on aiming for the centre of the picture.
  ///
  /// Except in a seek burst. The double-tap recognizer pairs taps two by two,
  /// so the third tap of a quick run arrives here alone — and pausing the film
  /// in the middle of a rewind is not what that tap meant. While the last seek
  /// is still recent, a lone tap keeps seeking the same way instead.
  void _handleSideZoneTap(int seconds) {
    final last = _lastSideSeekAt;
    if (last != null &&
        DateTime.now().difference(last) <
            _PlayerScreenState._sideSeekBurstWindow) {
      _handleDoubleTapSeek(seconds);
      return;
    }
    _handleVideoTap(togglePlayback: true);
  }

  /// L'image dans l'image d'ordinateur : la fenêtre du navigateur ou celle de
  /// l'app, selon la plateforme — voir [DesktopPictureInPicture].
  Future<void> _toggleDesktopPictureInPicture() async {
    _popups.dismissTop();
    await DesktopPictureInPicture.toggle(
      aspect: _playerController.videoAspectRatio,
    );
  }

  void _handleDesktopPictureInPictureChanged() {
    // Dans le navigateur la page reste entière : rien à cacher.
    final inPip = DesktopPictureInPicture.shrinksWindow &&
        DesktopPictureInPicture.active.value;
    if (!mounted || _inDesktopPip == inPip) return;
    if (inPip) {
      _controlsTimer?.cancel();
      _introFade.interrupt();
    }
    _safeSetState(() {
      _inDesktopPip = inPip;
      if (inPip) _showControls = false;
    });
  }

  Future<void> _toggleFullscreen() => WindowControls.toggleFullScreen();

  /// The player hides the caption bar, which was the only handle the window
  /// had: without this, a film started on one screen could not be carried to
  /// another. Dragging the picture moves the window instead — a click that
  /// barely moves stays a click, see [PointerClickZone.dragSlop].
  ///
  /// En plein écran, glisser l'image en sort d'abord : c'est le geste de qui
  /// veut emmener le film ailleurs, et une fenêtre qui couvre l'écran n'a nulle
  /// part où aller ([WindowControls.startDragging] s'en charge).
  ///
  /// [stillHeld] est relu avant de lancer le déplacement — voir
  /// [PointerDragStart].
  Future<void> _startWindowDrag(bool Function() stillHeld) async {
    if (!stillHeld()) return;
    await WindowControls.startDragging();
  }

  Future<void> _exitFullscreenIfActive() => WindowControls.setFullScreen(false);

  /// Ce que l'index de la roue crantée ne répète pas : dans tous les
  /// arrangements, les sous-titres et l'audio ont leur bouton, les chapitres
  /// leur onglet (ADR-0136, ADR-0137, ADR-0139).
  static const Set<OnyxMenuSection> _essentialsOffIndex = {
    OnyxMenuSection.subtitles,
    OnyxMenuSection.audio,
    OnyxMenuSection.chapters,
  };

  /// Chrome Onyx settings menu, anchored to the button that opened it.
  ///
  /// [standalone] : le menu d'un seul réglage, ouvert par son bouton rond
  /// (ADR-0130). Le bouton reste allumé tant qu'il est ouvert.
  void _showOnyxSettingsMenu({
    OnyxMenuSection section = OnyxMenuSection.root,
    required BuildContext? anchor,
    bool standalone = false,
  }) {
    // Le menu est posé dans la couche mise à l'échelle sur téléviseur
    // (voir [PlayerTvScale]) : on le place dans ses coordonnées.
    final screen = MediaQuery.sizeOf(context);
    final scale = PlayerTvScale.factorFor(screen.width, isTv: TvMode.isTv);
    final screenSize = screen / scale;
    final placement = placeSettingsPopup(anchor, screenSize, scale: scale);
    _popups.insert(
      context,
      (dismiss) => PlayerSettingsPopup(
        placement: placement,
        screenSize: screenSize,
        onDismiss: dismiss,
        child: OnyxSettingsMenu(
          session: _playerController.session,
          playerController: _playerController,
          episodeNav: _episodeNav,
          currentMode: _displayMode,
          onModeChanged: _updateDisplayMode,
          playbackRate: _playbackRate,
          playbackRates: _PlayerScreenState._playbackRates,
          onRateChanged: _setPlaybackRate,
          onSeekToAbsolute: _seekTo,
          initialSection: section,
          standalone: standalone,
          indexOmits: _PlayerChrome._essentialsOffIndex,
          onClose: dismiss,
        ),
      ),
    );
    // Après l'insertion : elle ferme d'abord le menu précédent, qui éteint
    // son bouton en partant. La roue crantée s'allume comme les autres, et
    // sur un écran tenu en main tout menu ouvert efface les commandes du
    // milieu.
    _update(() => _openMenu = section);
  }

  /// L'onglet « Regarder ensemble » existe partout où un serveur peut héberger
  /// une séance — pas pour le visiteur d'un lien de partage, qui n'a pas de
  /// compte pour en ouvrir une.
  VoidCallback? get _watchPartyAction {
    final api = _apiClient;
    if (api == null || api.isGuest) return null;
    return () => _showTab(OnyxTab.watchParty);
  }

  Future<void> _setPlaybackRate(double rate) async {
    await _playerController.session.setRate(rate * _party.rateFactor);
    _playerController.playbackSpeed = rate;
    if (!mounted) return;
    _update(() => _playbackRate = rate);
    _showControlsTransient();
  }

  /// Downloaded-ahead fraction for the Chrome Onyx scrubber.
  double get _bufferedFraction {
    final total = _playerController.duration.inSeconds;
    if (total <= 0) return 0;
    final buffered =
        _playerController.position + _playerController.session.bufferedAhead;
    return (buffered.inSeconds / total).clamp(0.0, 1.0);
  }

  /// Chapter starts as fractions, for the Chrome Onyx scrubber ticks. Empty when the
  /// backend found no chapters — the bar then reads as a plain timeline.
  List<double> get _chapterMarks {
    final chapters = _episodeNav?.chapters ?? const [];
    final total = _playerController.duration.inSeconds;
    if (chapters.isEmpty || total <= 0) return const [];
    return [
      for (final chapter in chapters)
        (chapter.startTime / total).clamp(0.0, 1.0),
    ];
  }

  /// Le lecteur attend quelque chose : la première image, un changement de
  /// qualité, ou le tampon après une recherche. Une seule réponse pour
  /// l'anneau d'attente et pour le bouton lecture qui lui cède la place.
  ///
  /// Une lecture figée que rien n'a relancée n'attend plus : elle a son
  /// panneau, comme un démarrage qui a dépassé son délai.
  ///
  /// Derrière un saut d'intro couvert (`IntroSkipFade.holdsScreen`), l'attente
  /// ne se montre pas : l'écran est au fondu, qui ne se rend qu'une fois le
  /// moteur reparti ([_engineWaits]). Allumé dessous, l'anneau restait le
  /// temps de son propre fondu sur le film qui reprenait.
  bool get _awaitingPicture => _engineWaits && !_introFade.holdsScreen;

  /// Le moteur attend son image, que cela se montre ou non.
  bool get _engineWaits =>
      !_playerController.rescueExhausted &&
      playerAwaitsPicture(
        hasFirstFrame: _playerController.hasFirstFrame,
        startupStalled: _startupStalled,
        isSwitchingQuality: _playerController.isSwitchingQuality,
        isBuffering: _playerController.isBuffering,
      );

  /// L'anneau d'attente, là où est lecture/pause sur un écran tenu en main,
  /// au milieu ailleurs (ADR-0140). La clé garde son tour en cours quand une
  /// autre couche se pose avant lui dans la pile.
  Widget _buildLoadingRing(bool isTv) => PlayerLoadingSpinner(
        key: const ValueKey('player-wait'),
        visible: _awaitingPicture,
        // Un épisode préchargé montre son image avant ce délai : un anneau
        // d'un quart de seconde ne ferait que clignoter.
        quietFor: widget.prepared == null
            ? Duration.zero
            : const Duration(milliseconds: 800),
        isTv: isTv,
        centreAt: _handheld ? OnyxChromeTheme.handheldCentreAt : 0.5,
      );

  /// L'image d'arrivée d'un saut d'intro, à la place exacte de l'image du
  /// film : le cadrage que le moteur d'ici applique vraiment.
  Widget _buildSkipArrival() => SkipArrivalFlight(
        fade: _introFade,
        arrival: _playerController.timelinePreviews?.arrival,
        fit: engineVideoFit(_displayMode.fit),
        aspectRatio: _playerController.videoAspectRatio,
        activeArea: engineFramesActiveArea
            ? _playerController.mediaTracks?.activeArea
            : null,
      );

  Widget _buildChrome(bool isTv) {
    final nav = _episodeNav;
    return OnyxControlsLayer(
      visible: _controlsVisible,
      timelineOnly: _keySeek.timelineOnly,
      seekDelta: _keySeek.delta,
      timelineAnchorKey: _timelineAnchorKey,
      isPlaying: _playerController.wantsPlay,
      isLoading: _awaitingPicture,
      position: _displayedPosition,
      duration: _playerController.duration,
      buffered: _bufferedFraction,
      onPlayPause: _togglePlayPause,
      onRewind: () => _seekRelative(-10),
      onForward: () => _seekRelative(10),
      // The scrubber under the remote chains its steps instead
      // of seeking on each one — see [_remoteSeekStep].
      onScrubStepBack: () => _remoteSeekStep(-1),
      onScrubStepForward: () => _remoteSeekStep(1),
      // Walking the chrome is using it: the countdown that
      // hides it starts over.
      onRemoteNavigate: _hideControlsWithDelay,
      onSeekFraction: _seekToFraction,
      // Hold the chrome open for the whole drag, then start
      // the hide countdown again on release.
      onScrubbingChanged: _holdChromeWhile,
      title: _info.showTitle,
      overline: _info.overline,
      logoUrl: _mediaLogoUrl,
      isEpisode: _info.isEpisode,
      volume: _volumeShown.resolve(_playerController.session.volume),
      onVolumeChanged: (v) {
        _volumeShown.request(v);
        _playerController.session.setVolume(v);
      },
      brightness: _screenBrightness,
      onBrightnessChanged: _setScreenBrightness,
      // Same deal as the scrubber: the chrome cannot fade out
      // from under a finger that is still on it.
      onBrightnessDraggingChanged: _holdChromeWhile,
      onBack: _leavePlayer,
      hasSubtitles: _playerController.hasSubtitleTracks,
      onToggleSubtitles: () => _showOnyxSettingsMenu(
        section: OnyxMenuSection.subtitles,
        anchor: _subtitlesButtonKey.currentContext,
      ),
      onOpenAudio: () => _showOnyxSettingsMenu(
        section: OnyxMenuSection.audio,
        anchor: _subtitlesButtonKey.currentContext,
      ),
      onOpenSettings: () => _showOnyxSettingsMenu(
        anchor: _settingsButtonKey.currentContext,
      ),
      onOpenMenu: (section, anchor) => _showOnyxSettingsMenu(
        section: section,
        anchor: anchor,
        // La roue crantée ouvre l'index ; les autres boutons, leur réglage.
        standalone: section != OnyxMenuSection.root,
      ),
      openMenu: _openMenu,
      // Sur un téléviseur et dans une grande fenêtre, les onglets sont dans
      // le chrome, avec leur volet. Ailleurs la même liste alimente la
      // feuille du bas, ouverte par un bouton de la rangée
      // (`_buildOverChrome`).
      tabs: _chromeCarriesTabs ? _tabEntries : const <OnyxTabEntry>[],
      openTab: _tabs.open,
      onTabChanged: _tabs.show,
      onToggleFullscreen: _toggleFullscreen,
      onTogglePictureInPicture: DesktopPictureInPicture.supported
          ? _toggleDesktopPictureInPicture
          : null,
      onLockScreen: _handheld ? _lockScreen : null,
      onSendToDevice:
          !isTv && _canSendToDevice ? () => unawaited(_sendToDevice()) : null,
      onCast: !isTv && _canCast ? () => unawaited(_castToTv()) : null,
      onSkipNext: nav?.nextEpisode != null ? _goToNextEpisode : null,
      onSkipPrevious:
          _episodesPanel.previousEpisode != null ? _goToPreviousEpisode : null,
      onOpenEpisodes: _info.isEpisode && _apiClient != null
          ? () => _showTab(OnyxTab.episodes)
          : null,
      onOpenInfo: () => _showTab(OnyxTab.info),
      onSkipIntro: (nav?.showSkipIntro ?? false) ? _skipIntroFromControl : null,
      skipIntroCountdown: nav?.introAutoSkipCountdown,
      onSkipIntroHold: nav?.holdIntroAutoSkip,
      skipIntroTarget: nav != null && nav.showSkipIntro
          ? Duration(seconds: nav.introSkipTarget)
          : null,
      skipSegment: nav?.skipSegment ?? SkipSegment.intro,
      chapterMarks: _chapterMarks,
      settingsButtonKey: _settingsButtonKey,
      subtitlesButtonKey: _subtitlesButtonKey,
      isTv: isTv,
      handheld: _handheld,
      handheldFullscreen: _handheld && AppPlatform.isTouchBrowser,
      playPauseFocusNode: _playPauseFocusNode,
      progressFocusNode: _progressFocusNode,
      // Row by row, and only the rows the camera is actually
      // on. Padding the layer would have stepped the whole
      // interface aside for something in the way of one control.
      cutouts: DisplayCutouts.rects(context),
      // Only non-null once the first frame is on screen.
      previews: _playerController.timelinePreviews,
      remoteSeekPending: _remoteSeek.target != null,
      // The phone has volume keys; the desktop has nothing but
      // this.
      showVolume: !AppPlatform.isMobile,
      scale: _chromeScale,
    );
  }
}
