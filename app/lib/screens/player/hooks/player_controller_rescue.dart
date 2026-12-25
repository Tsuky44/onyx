part of 'use_player_controller.dart';

/// Le rattrapage d'une lecture figée après sa première image. La décision et
/// l'attente sont dans [PlaybackRescue] ; ici, seulement ce que fait chaque
/// échelon.
extension PlayerControllerRescue on PlayerController {
  PlaybackRescue _newRescue() {
    final trace = StallTrace(
      wanted: () => wantsPlay && hasFirstFrame && AppForeground.isVisible,
      positionMs: () => position.inMilliseconds,
      engine: _engineState,
    );
    final frames = LiveFrameProbe(
      session: () => session,
      visible: () => AppForeground.isVisible,
    );
    final starved = _newStarvedWatch();
    return PlaybackRescue(
      waiting: () => isBuffering,
      // Avant la première image, c'est le délai de démarrage qui veille.
      busy: () =>
          !hasFirstFrame ||
          isSwitchingQuality ||
          _hlsSwapInFlight ||
          (_cuts?.isRecovering ?? false),
      positionSeconds: () => position.inSeconds,
      alive: () => !_disposed,
      run: _runRescue,
      advancing: _shouldAdvance,
      positionMs: () => position.inMilliseconds,
      frames: frames.read,
      onSample: (count) {
        trace.sample(count);
        starved.sample();
      },
      onFrozen: (seconds) => ClientLog.error(
          'Player: lecture figée à ${seconds}s sans tampon — le moteur se '
          'dit en lecture (${currentQuality ?? 'Direct Play'}), '
          '${(_rescue?.isFrozenUnderRunningClock ?? false) ? 'la position avance mais aucune image ne s’affiche' : 'la position ne bouge plus'}'),
    );
  }

  /// Un tampon vide en pleine lecture, sans recherche ni panne annoncée : la
  /// source ne livre plus rien. Traité comme une coupure, qui se réessaie tant
  /// que le serveur ne répond pas.
  ///
  /// Le fichier d'origine seulement : rouvrir une session HLS relancerait
  /// FFmpeg, ce qui aggraverait un serveur qui peine déjà à transcoder.
  StarvedPlayback _newStarvedWatch() => StarvedPlayback(
        starving: () =>
            wantsPlay &&
            hasFirstFrame &&
            isBuffering &&
            !isSwitchingQuality &&
            !isDraggingSlider &&
            !rescueExhausted &&
            currentQuality == null &&
            _localFilePath == null &&
            AppForeground.isVisible &&
            !(_cuts?.isRecovering ?? false),
        positionMs: () => position.inMilliseconds,
        aheadMs: () => session.bufferedAhead.inMilliseconds,
        onStarved: (waited) {
          final cuts = _cuts;
          if (cuts == null) return;
          ClientLog.error('Player: tampon vide à ${position.inSeconds}s, rien '
              'reçu depuis $waited s — flux rouvert');
          unawaited(_recoverCut(cuts, position.inSeconds));
        },
      );

  /// L'état du moteur en clair, pour [StallTrace] : ce qu'il dit de lui-même,
  /// et non ce qu'on lui a demandé.
  String _engineState() => StallTrace.describeEngine(
        playing: session.isPlaying,
        buffering: session.isBuffering,
        reopening: isSwitchingQuality,
        frozen: isPlaybackFrozen,
        ahead: session.bufferedAhead,
        source: currentQuality ?? 'Direct Play',
      );

  /// La lecture se dit en cours mais ne défile plus. La séance partagée la
  /// traite comme un chargement : les autres l'attendent, et ne la font plus
  /// sauter vers eux pendant qu'on la rouvre.
  bool get isPlaybackFrozen => _rescue?.isFrozen ?? false;

  /// Tout dit que la position doit avancer : demandée, annoncée en lecture par
  /// le moteur (une pause du système — appel, casque débranché — ne l'est
  /// pas), hors du générique, et pas déjà rendue à l'écran d'échec.
  bool _shouldAdvance() =>
      wantsPlay &&
      isPlaying &&
      !isDraggingSlider &&
      !rescueExhausted &&
      (duration <= Duration.zero ||
          duration - position > const Duration(seconds: 5));

  /// Une panne du moteur après la première image, qui n'est pas une source
  /// coupée : elle n'allait qu'au journal, sous un écran noir.
  void _rescueAfterFailure(PlaybackFailure failure) {
    ClientLog.error('Player: panne en cours de lecture — $failure');
    _rescueFailure = failure;
    _rescue?.noteFailure(
      position.inSeconds,
      undecodable: failure.undecodable(transcoded: currentQuality != null),
    );
  }

  Future<bool> _runRescue(RescueStep step, int seconds) async {
    switch (step) {
      case RescueStep.reopen:
        // Un téléchargement n'a pas de flux à redemander au serveur.
        if (_localFilePath != null) return false;
        ClientLog.error('Player: lecture figée à ${seconds}s — flux rouvert');
        try {
          return await _reopenAfterCut(seconds);
        } catch (_) {
          // L'anneau du changement de qualité ne doit pas rester allumé sur
          // une réouverture qui n'a pas eu lieu.
          isSwitchingQuality = false;
          _onQualitySwitchingChanged?.call();
          rethrow;
        }
      case RescueStep.transcode:
        // Déjà transcodé, ou un fichier local que le serveur n'a pas : rien
        // d'autre à ouvrir.
        if (currentQuality != null || _localFilePath != null) return false;
        final quality = nativeTierKey(mediaTracks?.video?.height ?? 0);
        ClientLog.error('Player: lecture figée à ${seconds}s — repli HLS '
            '$quality');
        _directPlayRuledOut = true;
        _autoCeilingKey = quality;
        await switchToQuality(quality, startSeconds: seconds);
        return true;
      case RescueStep.giveUp:
        ClientLog.error('Player: lecture figée à ${seconds}s — abandon');
        // Pendant que la séance est encore vivante côté serveur — voir
        // [PlaybackReporter.flushLogs].
        final api = _apiClient;
        if (api != null) _reporter.flushLogs(api);
        rescueExhausted = true;
        _onFailure?.call();
        return true;
    }
  }
}
