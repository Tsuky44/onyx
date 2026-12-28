part of 'use_player_controller.dart';

/// L'ouverture d'un média : le droit de lecture, la source (fichier local,
/// Direct Play ou session HLS), les abonnements au moteur, puis le départ au
/// point de reprise.
extension PlayerControllerStartup on PlayerController {
  Future<void> init({
    required Media media,
    required ApiClient apiClient,
    required VoidCallback onCompleted,
    required VoidCallback onPositionChanged,
    required VoidCallback onDurationChanged,
    VoidCallback? onPlayingChanged,
    VoidCallback? onQualitySwitchingChanged,
    VoidCallback? onBufferingChanged,
    VoidCallback? onFirstFrame,
    VoidCallback? onTracksChanged,
    VoidCallback? onFailure,
    PlayerPlaybackPreferences? inheritedPreferences,
    int knownDurationSeconds = 0,
    Future<int>? resumePositionFuture,
    int? provisionalResumeSeconds,
  }) async {
    _mark('init');
    _reporter.markLogStart();
    // Le ticket ne dépend ni du moteur ni de son réglage : il part avant eux
    // et court pendant `prepare` et le tuning, au lieu de s'y ajouter (0,3 à
    // 1,1 s mesurées sur Android TV, en série derrière 0,1 à 0,6 s de moteur).
    // Pas pour le visiteur d'un lien de partage : son média porte l'identifiant
    // d'un autre serveur, qui peut être celui d'un téléchargement d'ici.
    _localFilePath = apiClient.isGuest
        ? null
        : localPlaybackPath(media.id);
    final prepared = _preparedFor(media.id, apiClient);
    if (prepared == null) _sessionPreopened = false;
    final Future<PlaybackAccess>? accessFuture = _localFilePath == null
        ? _accessFrom(prepared, apiClient, media.id)
        : null;
    // L'échec est relu à l'`await` plus bas ; sans ceci, une sortie anticipée
    // (moteur qui échoue, écran fermé) le laisserait remonter sans preneur.
    accessFuture?.ignore();
    // La connexion du moteur vers le serveur s'ouvre pendant le ticket, pas
    // après lui (voir [PlaybackSession.warmConnection]).
    if (_localFilePath == null) {
      // `Future.sync` : une erreur levée avant même le premier `await` du
      // moteur rejoint le `catchError` au lieu d'interrompre l'ouverture.
      unawaited(Future.sync(() => session.warmConnection(apiClient.baseUrl))
          .catchError((Object e) {
        // Sans préchauffage, le moteur ouvre sa connexion à l'ouverture,
        // comme avant : rien à montrer pour si peu.
        debugPrint('Player: préchauffage réseau non fait: '
            '${redactPlaybackDiagnostic(e)}');
      }));
    }
    // La liste des pistes part avec le ticket au lieu d'attendre l'ouverture :
    // elle revient d'ordinaire avec lui, et c'est elle qui dit si la puce
    // décode l'image de ce fichier (voir [PlayerControllerDirectPlayGate]).
    final tracksFuture = prepared?.tracks ?? _loadTracks(apiClient, media.id);
    tracksFuture.ignore();
    MediaTracks? arrivedTracks;
    tracksFuture.then((tracks) {
      arrivedTracks = tracks;
    }).ignore();
    // Sans choix transmis par l'épisode qu'on quitte, c'est celui que le
    // compte a retenu pour la série (ADR-0044). La demande part avec le
    // ticket : partie après `prepare` et le réglage du moteur, qui construit
    // maintenant ExoPlayer, sa fenêtre de 700 ms commençait en retard et
    // l'ouverture l'attendait au-delà du ticket.
    _seriesMemory = SeriesTrackMemory.forMedia(apiClient, media);
    final seriesChoice = inheritedPreferences == null
        ? _seriesMemory?.load(cacheFirst: _localFilePath != null)
        : null;
    // Relue à l'`await` plus bas, comme le ticket.
    seriesChoice?.ignore();
    // Un moteur repris au vestiaire peut encore décharger le film précédent.
    // Ouvrir par-dessus est ce qui laissait une lecture derrière un indicateur
    // qui ne s'arrêtait jamais.
    await session.prepare();
    if (_disposed) {
      _releaseEarlyAccess(accessFuture);
      return;
    }
    _mark('engine');
    _resumePositionFuture = resumePositionFuture;
    // Must run before media_kit injects hls.js: the bridge intercepts the
    // assignment of `window.Hls` so it can reclaim abandoned instances later.
    WebPlayback.install();

    try {
      if (_sessionPreopened) {
        await prepared?.promote();
      } else {
        await session.applyDirectPlayTuning(PlaybackProfiles.current);
      }
    } catch (e) {
      debugPrint(
          "Player: failed to apply native MPV properties: ${redactPlaybackDiagnostic(e)}");
    }
    _mark('tuned');

    if (_disposed) {
      _releaseEarlyAccess(accessFuture);
      return;
    }
    _positionSubscription = session.positions.listen((pos) {
      if (_disposed) return;
      // A session swap retires one stream and starts another. Until the new one
      // is fully wired, mpv can still emit positions belonging to the old
      // stream, and combining those with the new start offset yields an
      // absolute position that belongs to neither — large enough, on a big
      // seek, to exceed the media duration and blow up the progress bar.
      if (_hlsSwapInFlight) return;
      // Pendant une ouverture, la barre montre l'endroit où l'on va, comme ce
      // qui part au serveur : le moteur rapporte encore 0:00 en chargeant, et
      // la barre posée au point de reprise y retombait une seconde.
      position = announced.of((currentQuality != null && _hlsStartOffset > 0)
          ? pos + Duration(seconds: _hlsStartOffset)
          : pos);
      // The clock advancing is the first moment the user is genuinely watching.
      if (isPlaying) {
        _notePlaying();
        _clockRunning = true;
        _maybeMarkFirstFrame();
      }
      onPositionChanged();
      _reporter.notice();
    });

    _playingSubscription = session.playingChanges.listen((playing) {
      if (_disposed) return;
      _setPlaying(playing);
      _reporter.notice();
    });

    _bufferingSubscription = session.bufferingChanges.listen((buffering) {
      if (_disposed) return;
      _setBuffering(buffering);
      _reporter.notice();
    });
    isBuffering = session.isBuffering;

    isPlaying = session.isPlaying;

    _durationSubscription = session.durations.listen((dur) {
      if (_disposed) return;
      // While transcoding we force the full media duration (MPV's reported
      // duration only covers the segments produced so far). During a swap
      // currentQuality may momentarily still read as Direct Play, so the swap
      // guard has to stand in for it — otherwise the growing HLS duration
      // overwrites the real one and every later position looks out of range.
      // Le fichier est ouvert et son index lu : l'étape entre `play` et la
      // première image.
      if (dur > Duration.zero) _mark('loaded');
      if (_hlsSwapInFlight || currentQuality != null) return;
      duration = dur;
      onDurationChanged();
    });

    _catchUpWithOpenSession();

    _cuts = _newCutRecovery();
    _rescue = _newRescue();
    _completedSubscription = session.completions.listen((_) {
      if (_disposed) return;
      // Un serveur qui s'arrête fait annoncer au moteur la fin du fichier :
      // loin du générique, ce n'en est pas une. Voir [StreamCutRecovery].
      if (_absorbCut()) return;
      onCompleted();
    });

    // Le moteur dit les dimensions à sa façon — `videoParams` pour mpv, la
    // taille intrinsèque de l'élément `<video>` sur le web, où mpv n'existe
    // pas. La différence est descendue dans la session : c'en est une entre
    // moteurs, pas entre écrans.
    _videoParamsSubscription = session.videoParamChanges.listen((params) {
      if (_disposed) return;
      final aspect = params.aspect;
      if (aspect == null || aspect <= 0) return;
      // Le décodeur connaît les dimensions : il a lu l'en-tête de la vidéo,
      // pas encore forcément peint une image.
      _mark('decoder');
      videoAspectRatio = aspect;
      _videoParamsReady = true;
      _maybeMarkFirstFrame();
    });

    // Le moteur qui sait que sa première image est à l'écran le dit : le
    // cache se lève à l'image même, sans attendre que l'horloge ait avancé.
    _firstFrameSubscription = session.firstFrames.listen((_) {
      if (_disposed) return;
      _mark('picture');
      _videoParamsReady = true;
      _clockRunning = true;
      _maybeMarkFirstFrame();
    });

    _failureSubscription = session.failures.listen((failure) {
      if (_disposed) return;
      unawaited(_handleFailure(failure));
    });

    _media = media;
    _apiClient = apiClient;
    _knownDurationSeconds =
        knownDurationSeconds > 0 ? knownDurationSeconds : media.duration;
    if (_knownDurationSeconds > 0 && duration.inSeconds == 0) {
      duration = Duration(seconds: _knownDurationSeconds);
    }
    _onDurationChanged = onDurationChanged;
    // Un saut pose sa cible ici, des secondes avant que le moteur n'y soit
    // quand la session HLS se reconstruit : le serveur l'apprend aussitôt.
    _onPositionChanged = () {
      onPositionChanged();
      _reporter.notice();
    };
    _onPlayingChanged = onPlayingChanged;
    _onQualitySwitchingChanged = onQualitySwitchingChanged;
    _onBufferingChanged = onBufferingChanged;
    _onFirstFrame = onFirstFrame;
    _onTracksChanged = onTracksChanged;
    _onFailure = onFailure;

    // Le volume de l'épisode qu'on quitte, posé avant l'ouverture : le moteur
    // est neuf et partirait à 100 %, le temps d'un éclat de son.
    final carriedVolume = inheritedPreferences?.volume;
    if (carriedVolume != null) {
      unawaited(session.setVolume(carriedVolume).catchError((Object e) {
        debugPrint('Player: volume hérité non appliqué: $e');
      }));
    }

    // La séance s'ouvre ici, avant tout ce qui peut encore échouer : l'accès au
    // flux, l'ouverture du conteneur, le repli en transcodage.
    //
    // Le serveur ne rattache le journal d'une lecture qu'à une séance qu'il
    // connaît déjà (voir `playback_logs.go`). L'ouvrir seulement une fois
    // `play()` passé revenait donc à ne garder de journal que pour les lectures
    // qui ont démarré — c'est-à-dire précisément pas celles qu'on vient y
    // chercher. Une panne au démarrage écrivait sa ligne dans le tampon local,
    // puis la jetait faute de séance à qui la donner.
    //
    // Une ligne d'historique ouverte pour une lecture qui n'a jamais commencé
    // ne traîne pas : `finishHistoryRow` efface ce qui dure moins de trente
    // secondes, sauf quand le journal porte une erreur — ce qui est exactement
    // le cas qu'on veut retrouver.
    _reporter.open(mediaId: media.id, apiClient: apiClient);
    // Les mesures partent avec la séance, pas avec la première image : le temps
    // passé à ouvrir fait partie de ce qu'on veut pouvoir relire.
    _stats.start(session);

    if (accessFuture != null) {
      final access = await accessFuture;
      if (_disposed) {
        await access.close();
        return;
      }
      _adoptAccess(access);
      // Un média partagé arrive d'un autre serveur : son nom rejoint ceux
      // qu'on garde en cache DNS, pour les lectures suivantes.
      DnsWarmup.watch([access.origin]);
      _mark('ticket');
    }
    final streamUrl = _directPlaySource(apiClient, media.id);

    if (seriesChoice != null) {
      final stored = await seriesChoice;
      if (_disposed) return;
      if (stored != null) {
        inheritedPreferences = PlayerPlaybackPreferences.fromSeries(stored);
      }
    }

    if (inheritedPreferences != null) {
      _applyInheritedPreferences(inheritedPreferences);
    } else {
      _subtitlesExplicitlyOff = true;
      _selectedSubtitleLang = null;
      _selectedInternalSubId = null;
    }

    // Direct Play is a native-only path, plus the LG television (ADR-0076),
    // whose `<video>` opens the file with the TV's decoders. A desktop browser
    // cannot open the containers and audio codecs a private library is
    // actually made of, and the failure is
    // silent — picture, no sound, no message. Rather than open the file and back
    // out of it a moment later, the web waits for the track list and starts
    // straight in HLS, at the source's own resolution.
    var serverStart = false;
    if (!_hlsOnly) {
      // Which audio track to load with. The episode being carried over from
      // knows best; otherwise it is the user's standing preference, which lives
      // on this machine and costs nothing to read.
      final preferredAudioLang =
          inheritedPreferences?.audioLang ?? await _loadDefaultAudioLang();
      await _applyPreferredAudioLanguage(preferredAudioLang);

      _mark('prepared');
      // Resolve the resume point BEFORE opening, so mpv can be handed the offset
      // as part of the load itself. Playing from 0 and seeking afterwards meant
      // connecting, probing and buffering at the head of the file, then throwing
      // all of it away for a second connection at the real position — the whole
      // start-up cost paid twice, plus an audible blip from the first seconds.
      //
      // The lookup is already in flight (it starts before init), so this
      // normally costs nothing. If the server is slow to answer, give up on the
      // fast path rather than hold the picture hostage: -1 falls back to the
      // legacy open-then-seek in [startPlayback].
      //
      // A point already known on this device (the home row carries it) makes
      // the server's answer a confirmation rather than a prerequisite: it gets
      // a short head start, then the open goes ahead at the known point. The
      // server can take seconds when it first asks Emby, and missing the 1.5s
      // window used to mean opening at 0 and seeking — the whole start twice.
      var startAt = -1;
      if (resumePositionFuture != null) {
        final plan = resumeOpenPlan(provisionalResumeSeconds);
        try {
          startAt = await resumePositionFuture.timeout(plan.wait);
        } catch (_) {
          startAt = plan.fallbackSeconds;
          debugPrint('Player: reprise pas encore confirmée par le serveur — '
              'ouverture à ${startAt}s');
        }
      } else {
        startAt = 0;
      }
      if (_disposed) return;
      _mark('resume');
      if (startAt > 0) _startup.note('reprise à ${startAt}s');

      // Une image que la puce ne décoderait qu'en logiciel ne s'ouvre pas :
      // la liste des pistes, juste en dessous, demande la session au serveur
      // à cette seconde-là.
      serverStart = await _mustStartOnServer(tracksFuture);
      if (_disposed) return;
      if (serverStart) {
        _directPlayRuledOut = true;
        position = Duration(seconds: startAt > 0 ? startAt : 0);
        _mark('gated');
      } else if (_sessionPreopened && startAt <= 0) {
        // Le moteur est déjà sur la première image de ce fichier.
        _openedAtSeconds = 0;
        _mark('opened');
        _startup.note('préchargé');
      } else {
        // Sans l'attendre : pas encore là, la langue posée plus haut choisit.
        final known = arrivedTracks;
        if (known != null) {
          final defaultLang = await _loadDefaultAudioLang();
          if (_disposed) return;
          _aimAudioTrack(
              known,
              inheritedPreferences?.audioIndexIn(known.audio,
                      defaultLang: defaultLang) ??
                  PlaybackPreferencesStorage.pickAudioIndex(
                      known.audio, defaultLang));
        }
        await _openDirect(streamUrl, startAt);
      }
    }

    if (_disposed) return;
    unawaited(_loadMediaTracksAndPreferences(
      apiClient: apiClient,
      mediaId: media.id,
      inheritedPreferences: inheritedPreferences,
      pendingTracks: tracksFuture,
      nothingOpen: serverStart,
    ));

    if (inheritedPreferences == null || inheritedPreferences.subtitlesOff) {
      try {
        session.setSubtitles(const SubtitleSelection.none());
      } catch (_) {
        // Moteur pas encore prêt : la sélection est réappliquée au chargement.
      }
    }
  }

  /// Un ticket demandé d'avance dont personne ne se servira : l'écran a été
  /// fermé avant qu'il soit lu. On le rend au serveur quand il arrive.
  void _releaseEarlyAccess(Future<PlaybackAccess>? pending) {
    pending?.then((access) => access.close()).catchError((Object _) {
      // Pas de ticket à rendre : rien n'a été ouvert côté serveur.
    });
  }

  /// Ce que le moteur doit ouvrir en Direct Play : le fichier local s'il est
  /// là, l'URL de flux sinon. Un seul endroit décide, pour que le retour depuis
  /// le transcodage retombe sur la même source que l'ouverture initiale.
  String _directPlaySource(ApiClient apiClient, int mediaId) =>
      _localFilePath ??
      apiClient.getStreamUrl(mediaId, access: _playbackAccess);

  /// Dit au moteur, s'il sait s'en servir, la piste exacte à charger avec le
  /// fichier : la langue seule peut prendre l'autre piste française, et la
  /// corriger ensuite lui fait tout reconstruire. Pas pour un téléchargement,
  /// dont le fichier n'est pas forcément celui que le serveur décrit.
  void _aimAudioTrack(MediaTracks? tracks, int index) {
    if (session case final ExactAudioOpening opening) {
      opening.openingAudioStream = _localFilePath != null
          ? null
          : audioStreamIndexOf(index, tracks?.audio ?? const []);
    }
  }

  /// Ouvre le fichier lui-même à [startAt] ; négatif : point de reprise pas
  /// encore connu, l'ouverture se fait au début et `startPlayback` cherchera.
  Future<void> _openDirect(String url, int startAt, {bool play = false}) async {
    // Le point de reprise tient tant que le moteur n'y est pas : ce qu'il
    // rapporte en chargeant (0:00) ne passe ni à l'écran ni au serveur.
    if (startAt > 0) {
      position = Duration(seconds: startAt);
      announced.begin(position);
      _onPositionChanged?.call();
    }
    try {
      await session.open(
        url,
        start: startAt > 0 ? Duration(seconds: startAt) : null,
        play: play,
      );
      if (startAt >= 0) {
        _openedAtSeconds = startAt;
        if (startAt > 0) position = Duration(seconds: startAt);
      }
      announced.settle();
    } catch (e) {
      announced.release();
      ClientLog.error(
          "Player: failed to open stream: ${redactPlaybackDiagnostic(e)}");
    }
    _mark('opened');
  }

  /// La lecture commence par une session que le contrôleur demande lui-même
  /// au serveur, au point de reprise et lecture lancée : il n'y a ni `play` ni
  /// saut à lui appliquer de l'extérieur.
  bool get _startsOnServer =>
      !_hlsOnly && _directPlayRuledOut && _openedAtSeconds < 0;

  /// La seconde d'où cette lecture part, ou -1 quand le fichier est ouvert
  /// sans point de reprise connu.
  int get startPointSeconds =>
      _startsOnServer ? position.inSeconds : _openedAtSeconds;

  /// La réponse du serveur sur le point de reprise, arrivée après le départ
  /// (voir [settledResumePoint]) : elle déplace encore la lecture tant que
  /// personne n'a choisi sa place.
  Future<void> correctLateResume(int serverSeconds,
      {required int startedAt}) async {
    if (_disposed) return;
    if (!resumeNeedsLateCorrection(
      startedAt: startedAt,
      serverSeconds: serverSeconds,
      positionSeconds: position.inSeconds,
    )) {
      return;
    }
    debugPrint('Player: reprise confirmée après le départ, '
        'saut de ${startedAt}s à ${serverSeconds}s');
    final opening = _hlsQualityInFlight;
    if (_hlsSwapInFlight && opening != null) {
      // La session s'ouvre encore : la demande prend la file, où la dernière
      // gagne, et sera servie dès l'ouverture finie.
      _pendingHlsOpen = (quality: opening, startSeconds: serverSeconds);
      return;
    }
    await seekToAbsoluteSeconds(serverSeconds);
  }


  Future<void> _waitUntilSeekable() async {
    if (session.duration > Duration.zero) return;

    try {
      await session.durations
          .firstWhere((d) => d > Duration.zero)
          .timeout(const Duration(seconds: 8));
      return;
    } catch (_) {
      // Durée pas venue à temps : l'attente suivante prend le relais.
    }

    try {
      if (!session.isBuffering) {
        await session.bufferingChanges
            .firstWhere((b) => b)
            .timeout(const Duration(seconds: 3));
      }
      await session.bufferingChanges
          .firstWhere((b) => !b)
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      await Future.delayed(const Duration(milliseconds: 800));
    }
  }

  /// How far the server's resume point may sit from the one the stream was
  /// opened at before it is worth a seek.
  static const _resumeToleranceSeconds = resumeToleranceSeconds;

  /// Starts playback, optionally resuming at an absolute position in the media.
  Future<void> startPlayback({
    required int mediaId,
    required ApiClient apiClient,
    int resumeAtSeconds = 0,
  }) async {
    if (_disposed) return;
    if (_hlsOnly) {
      // On the web the resume point is part of the session: the server was asked
      // to start transcoding at that second, so there is nothing to seek to —
      // and a seek would land outside the window it is producing anyway. When
      // the session is not up yet (it waits on the track list, which normally
      // arrives after this runs), _startWebTranscode is what applies the offset,
      // and it opens with play:true.
      await session.play();
    } else if (_startsOnServer) {
      // La session du serveur s'ouvre au point de reprise, lecture lancée.
      // Un `play` avant elle ne porterait sur rien, et le saut de la branche
      // d'en dessous viserait la seconde absolue dans une session qui compte
      // depuis son propre début.
    } else if (currentQuality == null &&
        _openedAtSeconds >= 0 &&
        (resumeAtSeconds - _openedAtSeconds).abs() <= _resumeToleranceSeconds) {
      // Already positioned: init() opened the stream at this second via
      // `Media.start`, which media_kit applies inside mpv's `on_load` hook —
      // i.e. before the file is loaded, so the offset is part of the load
      // instead of a seek that undoes it. Nothing left to do but play. A few
      // seconds off the server's answer (the known point it confirmed) is not
      // worth a second start.
      await session.play();
    } else if (currentQuality == null &&
        _media != null &&
        (resumeAtSeconds > 0 || _openedAtSeconds > 0)) {
      // Fallback when the resume point arrived too late to be part of the open
      // (slow /progress response), or corrected the point it was opened at.
      // Start playing, wait for the first buffering cycle to complete, then
      // seek. Setting the mpv `start` property by hand
      // at this stage does not work with media_kit 1.2.6: open() returns before
      // mpv processes the loadfile command, and the immediate `start=0` reset
      // cancels the resume offset before mpv applies it.
      await session.play();
      await _waitUntilSeekable();
      if (!_disposed) {
        await session.seek(Duration(seconds: resumeAtSeconds));
        position = Duration(seconds: resumeAtSeconds);
      }
    } else {
      await session.play();
    }
    _mark('play');
    _playbackStarted = true;
    if (_pendingPreferenceReapply) {
      _pendingPreferenceReapply = false;
      _reapplySelectionsAfterLoad();
    }
    startHeartbeat(mediaId: mediaId, apiClient: apiClient);
    _auto
      ..enabled = AutoQualityPreference.enabled
      ..start();
    _setPlaying(session.isPlaying);
    _scheduleDeferredSubtitleExtraction();
  }
}
