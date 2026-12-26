part of 'player_screen.dart';

/// Le clavier et la télécommande : à qui revient le focus, ce que fait chaque
/// touche, et le Retour qui défait les couches une à une.
extension _PlayerRemote on _PlayerScreenState {
  /// Whether the remote is currently walking the on-screen controls rather than
  /// driving playback.
  ///
  /// A television has exactly four direction keys and they have to do two jobs:
  /// scrub the film, and move between the buttons on the HUD. Which job they do
  /// is decided by who holds the focus. The player itself holds it by default,
  /// so arrows scrub — what a remote should do the moment a film is on.
  /// Pressing OK hands the focus to the control bar; from there the same arrows
  /// walk the buttons, and Back hands it straight back.
  bool get _remoteBrowsingControls =>
      TvMode.isTv &&
      // `hasFocus` and not merely "the player is not primary": the chrome
      // lives inside this node, so a button holding the focus keeps the
      // subtree focused. Focus that has escaped the subtree altogether is a
      // different state, and treating it as "browsing the controls" is what
      // used to wedge the chrome on screen forever.
      _keyboardFocusNode.hasFocus &&
      !_keyboardFocusNode.hasPrimaryFocus;

  /// Keeps the player holding the focus whenever nothing else legitimately is.
  ///
  /// The chrome's buttons are inside [_keyboardFocusNode], so a remote sitting
  /// on one still routes its keys through here. What has to be caught is the
  /// focus leaving the subtree: the chrome faded out from under it, a panel
  /// closed, a popup went away. From there the arrows reach nothing at all and
  /// the player looks frozen. A popup on the overlay is the one legitimate
  /// reason for the focus to be somewhere else.
  void _handlePlayerFocusChanged() {
    if (_isDisposing || !mounted) return;
    // Ni quand c'est la fenêtre entière qui a perdu le focus : le reprendre
    // fait avaler le clic suivant par Windows — voir [WindowFocusWatch], qui
    // rappelle cette méthode au retour.
    if (!_windowFocus.focused) return;
    // Not while this screen is on its way out, either: the screen coming up
    // underneath is taking the focus, and it is right to let it. Asked of the
    // widget tree instead — `ModalRoute.of` from here is an ancestor lookup on
    // an element that may already be deactivated, which throws.
    if (!_keyboardFocusNode.hasFocus && !_popups.isOpen && !_isLeaving) {
      _keyboardFocusNode.requestFocus();
      // On a television the player node is a parking spot, not a destination.
      // If the chrome is up — a menu just closed over it, a panel went away —
      // the remote belongs on a control, outlined, and not sitting invisibly
      // on the video with the arrows doing something else.
      _ensureRemoteInChrome();
      return;
    }
    // Read all over the build, and it just changed.
    _safeSetState(() {});
  }

  /// Un menu du lecteur vient de se fermer : la télécommande revient au
  /// chrome, le pointeur au lecteur. [origin] : voir
  /// [PlayerPopupHost.onDismissed].
  void _handlePopupDismissed(FocusNode? origin) {
    // Le bouton rond du menu qui se ferme s'éteint.
    if (_openMenu != null) _safeSetState(() => _openMenu = null);
    // The remote came from the control bar and has to go back to it, or the
    // next key press has nowhere to land.
    if (TvMode.isTv) {
      // Sous dpad, sur la commande même qui a ouvert le menu, comme le ferait
      // une route (ADR-0110, phase 7) ; l'ancien système la pose sur
      // lecture/pause, à l'identique.
      if (origin != null && TvNavScope.isActive(context)) {
        origin.requestFocus();
        _showControlsTransient();
      } else {
        _enterControlBar();
      }
      return;
    }
    _keyboardFocusNode.requestFocus();
    // Le chrome est resté affiché tout le temps du menu (voir
    // [chromeMayAutoHide]) : son compte à rebours repart d'ici.
    if (_showControls) _hideControlsWithDelay();
  }

  /// Hands the remote to the control bar, and puts the chrome up to receive it.
  void _enterControlBar([_RemoteEntry entry = _RemoteEntry.playPause]) {
    _remoteEntry = entry;
    _showControlsTransient();
  }

  RemoteSeek _createRemoteSeek() => RemoteSeek(onCommit: (target) {
        if (!mounted || _isDisposing) return;
        _seekTo(target);
        _safeSetState(() {});
      });

  KeySeek _createKeySeek() => KeySeek(onSeek: (target) {
        if (!mounted || _isDisposing || _isLeaving) return;
        unawaited(_seekTo(target));
      })
        ..addListener(_rebuild);

  /// One step of a remote seek: left or right, pressed or held.
  void _remoteSeekStep(int direction) {
    // A swipe on the Apple TV touchpad already moves the scrubber with the
    // finger ([_handleTouchpadMove]); the arrow the engine derives from that
    // same swipe would count it twice.
    if (!TvTouchpad.isSwiping) {
      final from = _displayedPosition.inSeconds;
      _remoteSeek.step(
        direction,
        fromSeconds: from,
        durationSeconds: _playerController.duration.inSeconds,
      );
      _keySeek.moved(from: from, to: _remoteSeek.target ?? from);
    }
    _showControlsTransient(timelineOnly: true);
  }

  /// Le doigt glisse sur le trackpad de l'Apple TV : là où gauche et droite
  /// feraient avancer le film (le film lui-même, ou la barre de lecture), la
  /// cible suit le doigt, d'autant plus loin qu'il va vite (ADR-0039).
  bool _handleTouchpadMove(TouchpadMove move) {
    if (!_isInitialized || _isDisposing || !TvMode.isTv) return false;
    // Un glissé vertical appelle les commandes, par les pas du trackpad.
    if (move.dx.abs() < move.dy.abs()) return false;
    if (_popups.isOpen || _pageOverImage) return false;
    final seeks =
        !_remoteBrowsingControls || _progressFocusNode.hasPrimaryFocus;
    if (!seeks) return false;
    _remoteEntry = _RemoteEntry.scrubber;
    final from = _displayedPosition.inSeconds;
    // Le doigt ne compte pas des appuis : il n'a que la vignette.
    _keySeek.clear();
    _remoteSeek.scrub(
      move.dx,
      speed: move.speed,
      fromSeconds: from,
      durationSeconds: _playerController.duration.inSeconds,
    );
    _showControlsTransient(timelineOnly: true);
    return true;
  }

  /// The position the chrome shows: a remote seek's target while one is
  /// pending, then the arrow keys' until the engine has reached it, the
  /// player's own otherwise.
  Duration get _displayedPosition {
    final target = _remoteSeek.target;
    if (target != null) return Duration(seconds: target);
    final position = _playerController.position;
    final shown = _keySeek.resolve(position.inSeconds);
    return shown == position.inSeconds ? position : Duration(seconds: shown);
  }

  /// The invariant that makes the remote legible: on a television, chrome on
  /// screen means something on it is outlined.
  ///
  /// The player used to keep the focus for itself while the HUD was up, which
  /// gave two indistinguishable states — same picture, same bar, but in one of
  /// them nothing was highlighted and the arrows scrubbed, and in the other a
  /// button was highlighted and the arrows walked. Which one you were in
  /// depended on whether the HUD had been woken by OK or by a seek. This
  /// collapses them into one: the HUD is up, something is outlined — the
  /// scrubber if the remote came in seeking, play/pause otherwise (see
  /// [_remoteEntry]).
  void _ensureRemoteInChrome() {
    if (!TvMode.isTv) return;
    if (_isDisposing || _isLeaving || !_showControls) return;
    // A popup or a page over the picture owns the focus while it is up, and
    // taking it back would trap the remote behind them. Le volet des onglets,
    // lui, fait partie du chrome d'un téléviseur : il ne retient rien.
    if (_popups.isOpen || _pageOverImage) return;

    // After the frame: a hidden chrome excludes its own controls from focus,
    // so until it is painted there is nothing for the focus to land on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isDisposing || _isLeaving) return;
      if (!_showControls || _popups.isOpen || _pageOverImage) return;
      // Already standing on a control — including one the user walked to.
      // Re-requesting would drag them back to the scrubber on every seek.
      if (_remoteBrowsingControls) return;
      final preferred = _remoteEntry == _RemoteEntry.scrubber
          ? [_progressFocusNode, _playPauseFocusNode]
          : [_playPauseFocusNode, _progressFocusNode];
      _remoteEntry = _RemoteEntry.playPause;
      for (final node in preferred) {
        if (node.context != null) {
          node.requestFocus();
          return;
        }
      }
      // Chromes with neither node fall back to whatever traversal reaches
      // first.
      _keyboardFocusNode.nextFocus();
    });
  }

  /// Takes the remote back off the control bar.
  void _leaveControlBar() {
    _keyboardFocusNode.requestFocus();
    _update(() => _showControls = false);
  }

  KeyEventResult _handlePlayerKeyEvent(FocusNode node, KeyEvent event) {
    if (!_isInitialized || _isDisposing) return KeyEventResult.ignored;
    // La question a ses deux boutons, et rien d'autre ne répond : une touche
    // qui relancerait la lecture y répondrait à la place de quelqu'un.
    if (_stillWatchingAsked) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    // Lu avant le geste, qui le retire : OK et Retour n'y font pas ce
    // qu'ils font ailleurs (ADR-0137).
    final pauseInfoShown = _pauseInfoShown;

    // Whatever the key turns out to do — even nothing at all — pressing one
    // means someone is watching, so the intro and the next episode stop
    // counting down.
    _noteUserActivity();

    final mediaResult = _mediaKeys.handleKeyboardEvent(event);
    if (mediaResult != null) return mediaResult;

    final browsingControls = _remoteBrowsingControls;

    // Any key pressed while the remote is on the control bar means the user is
    // there, so the hide countdown starts over — the same thing a mouse move
    // does for a pointer. Without it the bar would fade out mid-navigation.
    if (browsingControls) _hideControlsWithDelay();

    final action = routePlayerKey(
      event,
      isTv: TvMode.isTv,
      browsingControls: browsingControls,
      chromeVisible: _showControls,
      skipIntroShown: _episodeNav?.showSkipIntro ?? false,
      pauseInfoShown: pauseInfoShown,
      timelineOnly: _keySeek.timelineOnly,
    );
    switch (action) {
      case PlayerKeyIgnored():
        return KeyEventResult.ignored;
      case PlayerKeyConsumed():
        break;
      case PlayerKeySkipIntro():
        unawaited(_skipIntroFromControl());
      case PlayerKeyEnterControlBar():
        _enterControlBar(_RemoteEntry.playPause);
      case PlayerKeyTogglePlayback():
        _togglePlayPause();
      case PlayerKeyShortcut(:final match):
        _runShortcut(match);
      case PlayerKeyRemoteSeek(:final direction):
        _remoteEntry = _RemoteEntry.scrubber;
        _remoteSeekStep(direction);
      case PlayerKeySeek(:final seconds):
        _seekByKey(seconds);
      case PlayerKeyVolume(:final delta):
        _adjustVolume(delta);
      case PlayerKeyBack():
        // Sous dpad, la seconde moitié d'un Menu déjà reçu en `popRoute`
        // (l'Apple TV peut envoyer les deux) : avalée, sans quoi un appui
        // défait deux couches. Voir [TvBack.claimKey].
        if (!TvBack.claimKey(context)) break;
        // Retour devant l'écran de pause le retire, et rend le chrome.
        if (pauseInfoShown) {
          _showControlsTransient();
          break;
        }
        // Innermost first: an invitation card, a menu opened from the
        // chrome, then the tab panel, then the next-episode page, then the
        // control bar, and only then the player itself.
        if (_invite.back()) break;
        if (_popups.back()) break;
        if (_tabs.isOpen) {
          _closeTabs();
          break;
        }
        // Retour devant l'épisode suivant, c'est « plus tard ».
        if (_nextEpisodePageVisible) {
          _episodeNav?.deferNextEpisode();
          break;
        }
        if (browsingControls) {
          _leaveControlBar();
          break;
        }
        switch (playerBackKeyEnd(isTv: TvMode.isTv)) {
          case PlayerBackKeyEnd.leave:
            unawaited(_leavePlayer());
          case PlayerBackKeyEnd.exitFullscreen:
            unawaited(_exitFullscreenIfActive());
        }
    }
    return KeyEventResult.handled;
  }

  /// Le Retour du système (la télécommande, le geste du téléphone) : il défait
  /// la même pile que la touche, du plus intérieur au lecteur lui-même.
  Future<void> _handleBack() async {
    // Devant la question, Retour est une réponse : « non ».
    if (_stillWatchingAsked) {
      await _leavePlayer();
      return;
    }
    // Écran verrouillé, le Retour du système ne quitte pas le film : il
    // montre le cadenas, comme un appui sur l'image.
    if (_screenLocked) {
      _screenLockKey.currentState?.reveal();
      return;
    }
    // Retour devant l'écran de pause le retire, sans quitter le film.
    if (_pauseInfoShown) {
      _showControlsTransient();
      return;
    }
    // The remote's Back arrives here, not as a key event — and it has to
    // unwind the same stack the key path does, innermost first, or it
    // walks out of the film with a menu still open on top of it.
    if (_invite.back()) return;
    if (_popups.back()) return;
    if (_tabs.isOpen) {
      _closeTabs();
      return;
    }
    if (_nextEpisodePageVisible) {
      _episodeNav?.deferNextEpisode();
      return;
    }
    // On the control bar Back means "put that away", not "leave".
    if (_remoteBrowsingControls) {
      _leaveControlBar();
      return;
    }
    await _leavePlayer();
  }

  void _runShortcut(PlayerShortcutMatch match) {
    switch (match.shortcut) {
      case PlayerShortcut.playPause:
        _togglePlayPause();
      case PlayerShortcut.seekBack:
        _seekByKey(-10);
      case PlayerShortcut.seekForward:
        _seekByKey(10);
      case PlayerShortcut.toggleFullscreen:
        if (AppPlatform.isDesktop || AppPlatform.isWeb) {
          unawaited(_toggleFullscreen());
        }
      case PlayerShortcut.toggleMute:
        togglePlayerMute(_playerController.session);
        _showControlsTransient();
        _safeSetState(() {});
      case PlayerShortcut.nextEpisode:
        if (_episodeNav?.nextEpisode != null) _goToNextEpisode();
      case PlayerShortcut.seekToFraction:
        _seekToFraction(match.fraction);
      case PlayerShortcut.showHelp:
        unawaited(showPlayerShortcutsHelp(context));
    }
  }

  void _adjustVolume(double delta) {
    final session = _playerController.session;
    // Depuis ce que le curseur montre, pas depuis ce que le moteur a fini de
    // rapporter : à la molette, un second cran arrive avant le premier écho.
    final next =
        (_volumeShown.resolve(session.volume) + delta).clamp(0.0, 100.0);
    _volumeShown.request(next);
    session.setVolume(next);
    _showControlsTransient();
    _safeSetState(() {});
  }

  /// La molette d'une souris règle le volume, comme ↑ ↓.
  ///
  /// Passe par le résolveur de signaux : une liste qui défile dessous (les
  /// épisodes, les chapitres) le prend avant nous et garde sa molette.
  void _handlePointerSignal(PointerSignalEvent event) {
    // Un ordinateur seulement : un téléphone a ses touches de volume, un
    // téléviseur son propre réglage (voir `showVolume`).
    if (TvMode.isTv || AppPlatform.isMobile) return;
    final delta = playerWheelVolumeDelta(event);
    if (delta == null) return;
    GestureBinding.instance.pointerSignalResolver
        .register(event, (_) => _adjustVolume(delta));
  }

  /// Les touches média du système, et sur iPhone la carte « À l'écoute » de
  /// l'écran verrouillé, branchées sur les mêmes gestes que l'écran.
  PlayerMediaKeysBinding _newMediaKeys() => PlayerMediaKeysBinding(
        onPlayPause: _togglePlayPause,
        onRewind: () => _seekRelative(-10),
        onFastForward: _handleMediaFastForward,
        isPlaying: () => _playerController.wantsPlay,
        onSeekRelative: _seekRelative,
        onSeekTo: (seconds) => unawaited(_seekTo(seconds)),
        nowPlaying: () => switch (_playerController.session) {
          final NowPlayingSurface surface => surface,
          _ => null,
        },
      );

  void _handleMediaFastForward() {
    if (_episodeNav?.nextEpisode != null) {
      _goToNextEpisode();
    } else {
      _seekRelative(10);
    }
  }
}
