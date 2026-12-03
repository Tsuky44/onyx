part of 'player_screen.dart';

/// Ce lecteur et les autres appareils du compte : « Envoyer sur un
/// appareil », et la télécommande d'un téléphone qui le pilote (voir
/// [RemoteControlInbox] et docs/telecommande-telephone.md).
///
/// La télécommande passe par les gestes de l'écran : chaque ordre appelle ce
/// qu'appelle la touche du même nom, chaque réponse ce qu'appelle le bouton
/// de la question à l'écran.
extension _PlayerRemoteLink on _PlayerScreenState {
  bool get _canSendToDevice =>
      RemoteControlInbox.instance != null &&
      _apiClient != null &&
      !isDeviceVideoId(_info.media.id);

  /// Passe ce film sur un autre appareil du compte, à la seconde où il en est.
  Future<void> _sendToDevice() async {
    final api = _apiClient;
    if (api == null) return;
    final mediaId = _info.media.id;
    final navigator = Navigator.of(context, rootNavigator: true);
    _controlsTimer?.cancel();
    final result = await showSendToDeviceSheet(context,
        api: api, mediaId: mediaId, position: () => _playerController.position);
    if (!mounted || _isLeaving) return;
    if (result == null) {
      _hideControlsWithDelay();
      return;
    }
    _pauseByChoice();
    // Envoyé : ce lecteur n'a plus rien à jouer, la télécommande le remplace.
    // Sinon on pilote l'autre appareil, et le film reste ici, en pause.
    if (result.sent) await _leavePlayer();
    if (!navigator.mounted) return;
    openRemoteControl(navigator,
        api: api,
        device: result.device,
        expectedMediaId: result.sent ? mediaId : null);
  }

  /// Les ordres d'un autre appareil du compte arrivent à ce lecteur.
  PlayerRemoteControl _createRemoteControl() => PlayerRemoteControl(
        mediaId: () => _info.media.id,
        isGone: () => _isLeaving || _isDisposing || !mounted,
        isReady: () => _playerController.hasFirstFrame,
        isPlaying: () => _playerController.wantsPlay,
        togglePlayback: _togglePlayPause,
        seekTo: (seconds) => unawaited(_seekTo(seconds)),
        seekBy: _seekRelative,
        skipIntroNow: () => unawaited(_skipIntroFromControl()),
        goToNext: _goToNextEpisode,
        goToPrevious: _goToPreviousEpisode,
        chooseAudio: _chooseRemoteAudio,
        chooseSubtitle: _chooseRemoteSubtitle,
        respond: _answerRemote,
        showNotice: _party.showNotice,
        leave: () => unawaited(_leavePlayer()),
        open: (media, resumeAtSeconds) =>
            _navigateToEpisode(media, resumeAtSeconds: resumeAtSeconds),
        describe: _describeForRemote,
      );

  /// Ce que la télécommande montre de ce lecteur.
  ///
  /// Avant la première image, le moteur n'a encore ni pistes ni état : le
  /// titre suffit, en « démarrage ».
  RemotePlayerState _describeForRemote() {
    final controller = _playerController;
    final nav = _episodeNav;
    final ready = controller.hasFirstFrame;
    final session = ready ? controller.session : null;
    final phase = !ready
        ? RemotePlayerPhase.starting
        : session!.isBuffering
            ? RemotePlayerPhase.buffering
            : controller.wantsPlay
                ? RemotePlayerPhase.playing
                : RemotePlayerPhase.paused;

    RemotePrompt? prompt;
    var promptSeconds = 0;
    if (_stillWatchingAsked) {
      prompt = RemotePrompt.stillWatching;
    } else if (nav != null &&
        (nav.showLaunchLanguageCard || nav.showLanguageGapCard)) {
      prompt = RemotePrompt.languageGap;
    } else if (nav != null && _nextEpisodePageVisible) {
      prompt = RemotePrompt.nextUp;
      // Le compte à rebours ne court que s'il enchaînera vraiment.
      promptSeconds =
          nav.outroAutoPlayActive && !SleepTimer.instance.stopsAfterThisEpisode
              ? nav.outroCountdownSeconds
              : 0;
    }

    return RemotePlayerState(
      playback: phase,
      media: _remoteMediaInfo(),
      position: controller.position,
      duration: controller.duration,
      rate: phase == RemotePlayerPhase.playing ? controller.playbackSpeed : 0,
      skipIntro: nav?.showSkipIntro ?? false,
      nextEpisode: _remoteEpisode(nav?.nextEpisode),
      previousEpisode: _remoteEpisode(_episodesPanel.previousEpisode),
      audio: session == null
          ? const []
          : remoteAudioTracks(
              server: controller.mediaTracks?.audio,
              selectedIndex: controller.selectedAudioIndex,
              engine: session.audioTracks,
              engineCurrent: session.currentAudioTrack,
            ),
      subtitles: session == null
          ? const []
          : remoteSubtitleTracks(
              embedded: controller.listsEmbeddedSubtitles,
              server: controller.mediaTracks?.subtitles ?? const [],
              serverSelected: controller.selectedSubtitleLang,
              engine: session.subtitleTracks,
              engineCurrent: session.currentSubtitleTrack,
            ),
      prompt: prompt,
      promptSeconds: promptSeconds,
    );
  }

  RemoteMediaInfo _remoteMediaInfo() {
    final media = _info.media;
    final item = _info.item;
    final episode = _info.isEpisode;
    return RemoteMediaInfo(
      id: media.id,
      title: episode ? item?.episodeTitle ?? media.title : _info.showTitle,
      showTitle: episode ? _info.showTitle : '',
      season: episode ? media.seasonNumber ?? 0 : 0,
      episode: episode ? media.episodeNumber ?? 0 : 0,
      posterUrl: item?.displayPosterUrl ?? media.posterUrl ?? '',
    );
  }

  static RemoteEpisodeRef? _remoteEpisode(HomeMediaItem? item) => item == null
      ? null
      : RemoteEpisodeRef(
          id: item.media.id, title: item.episodeTitle ?? item.media.title);

  /// Le même choix que le menu « Audio » du lecteur.
  void _chooseRemoteAudio(String id) {
    final controller = _playerController;
    final choice = remoteAudioChoice(id,
        server: controller.mediaTracks?.audio,
        engine: controller.session.audioTracks);
    switch (choice) {
      case ServerAudioChoice(:final index):
        if (index != controller.selectedAudioIndex) {
          unawaited(controller.switchAudioTrack(index));
        }
      case EngineTrackChoice(:final track):
        unawaited(controller.session.setAudioTrack(track));
      case ServerSubtitleChoice() || null:
        // Une piste qui n'existe plus : rien à changer.
        break;
    }
  }

  /// Le même choix que le menu « Sous-titres » du lecteur ; vide les
  /// désactive.
  void _chooseRemoteSubtitle(String id) {
    final controller = _playerController;
    final choice = remoteSubtitleChoice(id,
        embedded: controller.listsEmbeddedSubtitles,
        server: controller.mediaTracks?.subtitles ?? const [],
        engine: controller.session.subtitleTracks);
    switch (choice) {
      case ServerSubtitleChoice(:final lang):
        unawaited(controller.setSubtitle(lang));
      case EngineTrackChoice(:final track):
        controller.selectInternalSubtitle(track);
      case ServerAudioChoice() || null:
        // Une piste qui n'existe plus : rien à changer.
        break;
    }
  }

  /// La réponse du téléphone à la question à l'écran ; une question qui n'y
  /// est plus (répondue ici entre-temps) ne se répond pas deux fois.
  void _answerRemote(RemotePrompt prompt, bool accept) {
    final nav = _episodeNav;
    switch (prompt) {
      case RemotePrompt.stillWatching:
        if (!_stillWatchingAsked) return;
        accept ? _confirmStillWatching() : unawaited(_leavePlayer());
      case RemotePrompt.languageGap:
        if (nav == null) return;
        if (nav.showLaunchLanguageCard) {
          accept ? _continueAtLaunch() : unawaited(_waitAtLaunch());
        } else if (nav.showLanguageGapCard) {
          accept ? _continueInOfferedLanguage() : _waitForAudioLanguage();
        }
      case RemotePrompt.nextUp:
        if (nav == null || !_nextEpisodePageVisible) return;
        accept ? _goToNextEpisode() : nav.deferNextEpisode();
    }
  }
}
