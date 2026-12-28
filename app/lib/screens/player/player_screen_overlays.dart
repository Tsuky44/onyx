part of 'player_screen.dart';

/// Ce qui se pose au-dessus du chrome : les onglets et leurs contenus, la page
/// de l'épisode suivant, les pages de fin, les annonces d'une séance.
extension _PlayerOverlays on _PlayerScreenState {
  // --- Onglets --------------------------------------------------------------

  /// Les onglets du lecteur, pour ce média et ce compte (ADR-0130). Les mêmes
  /// sous la barre d'un téléviseur et dans la feuille des autres écrans. Un
  /// onglet sans rien à montrer n'existe pas : pas d'épisodes pour un film,
  /// pas de chapitres sans chapitres, pas de séance hors ligne.
  List<OnyxTabEntry> get _tabEntries {
    final nav = _episodeNav;
    final chapters = nav?.chapters ?? const <VideoChapter>[];
    final party = _party.party;
    final media = _info.media;
    return [
      OnyxTabEntry(
        tab: OnyxTab.info,
        label: tr('Infos'),
        builder: (_) => PlayerInfoTab(
          media: media,
          title: _info.isEpisode
              ? (_info.item?.episodeTitle ?? media.title)
              : _info.showTitle,
          meta: _infoMeta,
          overview: media.overview,
          onPrevious: _episodesPanel.previousEpisode != null
              ? _goToPreviousEpisode
              : null,
          onNext: nav?.nextEpisode != null ? _goToNextEpisode : null,
        ),
      ),
      if (_info.isEpisode && _apiClient != null)
        OnyxTabEntry(
          tab: OnyxTab.episodes,
          label: tr('Épisodes'),
          builder: (_) => PlayerEpisodesTab(
            currentEpisodeId: media.id,
            seasons: _episodesPanel.seasons,
            selectedSeasonId:
                _episodesPanel.selectedSeasonId ?? _info.seasonId ?? 0,
            onSeasonChanged: (seasonId) =>
                unawaited(_episodesPanel.selectSeason(seasonId)),
            episodes: _episodesPanel.episodes,
            isLoading: _episodesPanel.isLoading,
            onEpisodeSelected: _navigateToEpisode,
          ),
        ),
      if (chapters.isNotEmpty)
        OnyxTabEntry(
          tab: OnyxTab.chapters,
          label: tr('Chapitres'),
          builder: (_) => PlayerChaptersTab(
            chapters: chapters,
            positionSeconds: _playerController.position.inSeconds,
            onSeek: (seconds) => unawaited(_seekTo(seconds)),
          ),
        ),
      if (_watchPartyAction != null)
        OnyxTabEntry(
          tab: OnyxTab.watchParty,
          label:
              party != null ? tr('Séance en cours') : tr('Regarder ensemble'),
          marked: party != null,
          // Les participants vont et viennent sans que le lecteur change :
          // l'onglet suit la séance elle-même. Le même widget hors séance et
          // en séance, pour que son bouton garde la télécommande quand l'une
          // devient l'autre.
          builder: (_) => ListenableBuilder(
            listenable: party ?? kAlwaysCompleteAnimation,
            builder: (_, __) => PlayerWatchPartyTab(
              code: party?.code,
              members: party?.members ?? const [],
              onStart: _party.start,
              onLeave: () =>
                  _party.leave(notice: tr('Vous avez quitté la séance')),
              loadInvitees: party?.invitees,
              invite: party?.invite,
            ),
          ),
        ),
      OnyxTabEntry(
        tab: OnyxTab.stats,
        label: tr('Stats'),
        builder: (_) => PlayerStatsTab(stats: _stats),
      ),
    ];
  }

  /// La ligne sous le titre de l'onglet « Infos ».
  String get _infoMeta {
    final media = _info.media;
    final duration = formatDuration(_info.knownDurationSeconds);
    if (!_info.isEpisode) {
      return [
        extractYear(media.releaseDate) ?? '',
        duration,
      ].where((part) => part.isNotEmpty).join(' · ');
    }
    final season = media.effectiveSeasonNumber;
    final episode = media.effectiveEpisodeNumber;
    return [
      _info.showTitle,
      if (season != null && episode != null && season > 0 && episode > 0)
        tr('Saison {0}, épisode {1}', [season, episode]),
      duration,
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  /// Un bouton de la barre ouvre le volet sur [tab] (hors téléviseur ; sur un
  /// téléviseur, c'est la télécommande qui l'ouvre en arrivant sur l'onglet).
  void _showTab(OnyxTab tab) {
    _popups.dismissTop();
    _keySeek.timelineOnly = false;
    _update(() => _showControls = true);
    _tabs.show(tab);
  }

  /// Le volet des onglets vient de s'ouvrir ou de se fermer : le chrome reste
  /// affiché tant qu'il est là, puis son compte à rebours repart.
  void _handleTabsOpenChanged(bool open) {
    if (open) {
      _controlsTimer?.cancel();
    } else if (!_isDisposing && mounted) {
      _hideControlsWithDelay();
    }
  }

  /// Retour devant le volet ouvert. Sur un téléviseur la télécommande revient
  /// d'abord sur la barre : c'est d'avoir quitté les onglets qui ferme le
  /// volet, et un onglet resté focalisé le rouvrirait au premier pas.
  void _closeTabs() {
    if (!_tabs.isOpen) return;
    if (TvMode.isTv && _progressFocusNode.context != null) {
      _progressFocusNode.requestFocus();
    }
    _tabs.close();
  }

  // --- Pages par-dessus l'image ---------------------------------------------

  /// La page de l'épisode suivant est à l'écran (ADR-0130). Jamais sous la
  /// question « Vous regardez encore ? », qui prend sa place.
  bool get _nextEpisodePageVisible =>
      (_episodeNav?.showNextEpisodePage ?? false) && !_stillWatchingAsked;

  /// Une page tient l'écran et l'image s'est rangée dans un coin : une carte
  /// de fin ou l'épisode suivant. Le chrome ne s'y pose pas.
  bool get _pageOverImage => _endCardVisible || _nextEpisodePageVisible;

  /// La page de l'épisode suivant, ou la question de la langue qui passe
  /// devant elle, vient d'arriver : un menu ou un volet resté ouvert lui
  /// disputerait la télécommande.
  void _handleEpisodeNavChanged() {
    final visible = _nextEpisodePageVisible ||
        (_episodeNav?.showLanguageGapCard ?? false);
    if (visible && !_nextStepWasVisible) {
      _popups.dismissTop();
      _tabs.close();
    }
    _nextStepWasVisible = visible;
    _introFade.follow(_episodeNav);
    _safeSetState(() {});
  }

  /// Les places de la page de l'épisode suivant, dans ses unités de mise en
  /// page (`PlayerTvScale`) : une seule mesure pour la page, pour l'image qui
  /// se range dans sa vignette et pour ce qui se pose par-dessus.
  NextEpisodeLayout _nextEpisodeLayout(bool isTv) {
    final screen = MediaQuery.sizeOf(context);
    final unit = PlayerTvScale.factorFor(screen.width, isTv: isTv);
    final size = screen / unit;
    return NextEpisodeLayout(
      size,
      insets: MediaQuery.paddingOf(context) / unit,
      textScaler: MediaQuery.textScalerOf(context),
      chrome: OnyxChromeTheme.metricsFor(
        size.width,
        scale: _chromeScale,
        tv: isTv,
        handheld: _handheld,
      ),
      // Un téléviseur n'a pas de bouton Retour : la télécommande en a un.
      backButton: !isTv,
      windowInset: isTv ? 0 : macOSWindowControlsTopInset,
    );
  }

  /// Le logo de la série, tel que le chrome l'affiche. La fiche en cache le
  /// porte même quand le lecteur ne l'a pas encore appliquée ; sans elle, le
  /// nom de la série suffit, sans requête de plus.
  String? get _nextEpisodeLogoUrl {
    final known = _mediaLogoUrl;
    if (known != null) return known;
    final detailsId = _info.logoDetailsId;
    return detailsId == null
        ? null
        : logoImageUrl(MediaDetailsCache.peek(detailsId)?.logoUrl);
  }

  /// « S2 E2 Saint-Paul » : l'épisode qui finit, contre sa vignette.
  String? get _currentEpisodeLabel {
    if (!_info.isEpisode) return _info.overline;
    final media = _info.media;
    final code = NextEpisodePage.codeOf(media);
    return [
      if (code != null && code.isNotEmpty) code,
      _info.item?.episodeTitle ?? media.title,
    ].join(' ');
  }

  /// La vignette où l'image se range devant l'épisode suivant. Pas dans la
  /// petite fenêtre du système : la page n'y est pas, l'image la remplit.
  VideoThumbnail? _videoThumbnail(bool isTv) {
    if (!_nextEpisodePageVisible || _inPip || _inDesktopPip) return null;
    final layout = _nextEpisodeLayout(isTv);
    final screen = MediaQuery.sizeOf(context);
    final unit = PlayerTvScale.factorFor(screen.width, isTv: isTv);
    final frame = layout.videoAt(unit);
    if (frame.isEmpty) return null;
    return VideoThumbnail(
      frame: frame,
      picture: VideoThumbnail.pictureIn(
        screen,
        fit: _displayMode.fit,
        aspectRatio: _playerController.videoAspectRatio,
        activeArea: _playerController.mediaTracks?.activeArea,
      ),
      radius: layout.videoRadius * unit,
    );
  }

  /// Où se pose l'annonce de « Regarder ensemble ». En haut au centre ; sous
  /// la barre du haut quand le chrome est à l'image, parce que l'heure y est
  /// au milieu (`OnyxTopRow`). Un écran tenu en main n'a pas l'heure : rien
  /// ne bouge.
  double _partyToastTop(bool isTv) {
    const rest = 20.0;
    if (!_controlsVisible || _keySeek.timelineOnly || _handheld) {
      return macOSWindowControlsTopInset + rest;
    }
    final screen = MediaQuery.sizeOf(context);
    final unit = PlayerTvScale.factorFor(screen.width, isTv: isTv);
    final m = OnyxChromeTheme.metricsFor(
      screen.width / unit,
      scale: _chromeScale,
      tv: isTv,
    );
    // La barre du haut est mise en page à l'échelle du lecteur, l'annonce
    // non : sa place se mesure à l'écran.
    final rowBottom = (m.topInset + OnyxTopRow.heightFor(m)) * unit;
    return macOSWindowControlsTopInset + rowBottom + 12;
  }

  /// Tout ce que la pile du lecteur pose entre le chrome et les voiles de
  /// chargement.
  List<Widget> _buildOverChrome(bool isTv) {
    final party = _party.party;
    final nav = _episodeNav;
    final screen = MediaQuery.sizeOf(context);
    // Les pages sont mises en page à l'échelle du lecteur (`PlayerTvScale`) :
    // la place de l'image rétrécie s'y mesure dans la même unité.
    final layoutWidth = isTv ? PlayerTvScale.designWidth : screen.width;
    final videoInset = layoutWidth * _videoScale;
    Widget page(Widget child) => PlayerTvScale.layer(isTv: isTv, child: child);
    final nextLayout =
        _nextEpisodePageVisible ? _nextEpisodeLayout(isTv) : null;
    final back = nextLayout?.backButton;

    return [
      // Regarder ensemble : les annonces (« alex a mis en pause ») et l'attente
      // d'un participant qui charge, en haut au centre.
      if (party != null || _party.noticeVisible)
        AnimatedPositioned(
          duration: AppMotion.move(context),
          curve: AppMotion.curve,
          top: _partyToastTop(isTv),
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Center(
              child: WatchPartyToast(
                message: party?.waitingMessage ?? _party.notice,
                visible: party?.waitingMessage != null || _party.noticeVisible,
              ),
            ),
          ),
        ),
      // Les pages viennent APRÈS le chrome dans la pile, pour se dessiner
      // dessus.
      if (nav != null && nextLayout != null) ...[
        page(NextEpisodePage(
          layout: nextLayout,
          nextEpisode: nav.nextEpisode!,
          showTitle: _info.showTitle.isNotEmpty
              ? _info.showTitle
              : nav.nextEpisode!.showTitle,
          logoUrl: _nextEpisodeLogoUrl,
          currentLabel: _currentEpisodeLabel,
          // Pas de compte à rebours vers un épisode que la minuterie de veille
          // ne laissera pas démarrer.
          countdownSeconds: nav.outroAutoPlayActive &&
                  !SleepTimer.instance.stopsAfterThisEpisode
              ? nav.outroCountdownSeconds
              : null,
          frozen: nav.outroAutoPlayFrozen,
          onPlayNext: _goToNextEpisode,
          onLater: nav.deferNextEpisode,
        )),
        // Toucher l'image rétrécie, c'est dire « plus tard » : elle reprend
        // l'écran.
        Positioned.fromRect(
          rect: nextLayout.videoAt(
            PlayerTvScale.factorFor(screen.width, isTv: isTv),
          ),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: nav.deferNextEpisode,
            ),
          ),
        ),
      ],
      // Tapping the shrunk video is a second way to say "no thanks": it
      // dismisses the page and gives the picture and the controls back. Placed
      // before the back button so that button, which sits inside this same
      // strip, still gets the tap.
      if (_endCardVisible)
        Positioned(
          top: 0,
          bottom: 0,
          left: 0,
          width: screen.width * _videoScale,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _dismissEndCard,
            ),
          ),
        ),
      // The only chrome that survives an end card: without it the page would
      // be a dead end, since every other way out is hidden. Devant l'épisode
      // suivant, il est à sa place du lecteur, à gauche du logo ; un téléviseur
      // n'en a pas, sa télécommande suffit.
      if (_endCardVisible || back != null)
        Positioned(
          top: back?.top ?? macOSWindowControlsTopInset + 12,
          left: back?.left ?? 20,
          child: CaptionPeekInset(
            child: PlayerBackButton(onTap: _leavePlayer),
          ),
        ),
      // Une seule page à la fois : la question de la langue se pose avant la
      // page de l'épisode suivant, ou à la place de la carte qui l'a lancée.
      if (nav != null && nav.showLaunchLanguageCard)
        page(LanguageGapOverlay(
          gap: nav.launchLanguageGap!,
          episode: _info.item,
          atLaunch: true,
          onContinue: _continueAtLaunch,
          onWait: () => unawaited(_waitAtLaunch()),
          onDismiss: _dismissEndCard,
          videoInset: videoInset,
        ))
      else if (nav != null && nav.showLanguageGapCard)
        page(LanguageGapOverlay(
          gap: nav.languageGap!,
          episode: nav.nextEpisode,
          onContinue: _continueInOfferedLanguage,
          onWait: _waitForAudioLanguage,
          onDismiss: _dismissEndCard,
          videoInset: videoInset,
        ))
      else if (nav != null && nav.showUpcomingEpisodeCard)
        page(UpcomingEpisodeOverlay(
          episode: nav.upcomingEpisode!,
          onDismiss: () => nav.dismissUpcomingEpisodeCard(),
          onPlayNext: nav.nextEpisode != null ? _goToNextEpisode : null,
          nextEpisodeNumber: nav.nextEpisode?.media.episodeNumber,
          videoInset: videoInset,
        )),
      if (nav != null &&
          nav.showNextSeasonCard &&
          !nav.showLanguageGapCard &&
          !nav.showLaunchLanguageCard)
        page(NextSeasonOverlay(
          season: nav.nextSeason!,
          submitting: _requestingNextSeason,
          onRequest: _requestNextSeason,
          onDismiss: () => nav.dismissNextSeasonCard(),
          onPlayNext: nav.isSeasonLookahead ? _goToNextEpisode : null,
          videoInset: videoInset,
        )),
      // Là où le chrome ne les porte pas sous sa barre (un écran tenu en
      // main, une fenêtre étroite), les onglets sont une feuille qui monte du
      // bas.
      if (!_chromeCarriesTabs && _tabs.isOpen)
        PlayerTabSheet(
          tabs: _tabEntries,
          open: _tabs.open!,
          onChanged: _tabs.show,
        ),
      // Une invitation à regarder ensemble, dix secondes en haut à droite,
      // par-dessus tout le reste : on doit pouvoir y répondre quelle que soit
      // la page ouverte (ADR-0148).
      if (_invite.shown case final invite?)
        page(Positioned(
          top: macOSWindowControlsTopInset + 20,
          right: 20,
          child: SafeArea(
            left: false,
            bottom: false,
            child: PlayerInviteOverlay(
              key: ValueKey(invite.id),
              invite: invite,
              serverBaseUrl: _apiClient?.baseUrl,
              joining: _invite.joining,
              onAccept: () => unawaited(_invite.accept()),
              onDecline: _invite.decline,
              onTimeout: _invite.timeout,
            ),
          ),
        )),
    ];
  }

  /// La carte d'invitation s'en va : si elle avait la télécommande, le
  /// lecteur la reprend, sans quoi OK ne répondrait plus à rien.
  void _restoreFocusAfterInvite() {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null ||
        focused.findAncestorWidgetOfExactType<PlayerInviteOverlay>() == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isDisposing) _keyboardFocusNode.requestFocus();
    });
  }
}
