part of 'use_player_controller.dart';

/// La reprise après une coupure du serveur en pleine lecture. La décision et
/// l'attente sont dans [StreamCutRecovery] ; ici, seulement la réouverture.
extension PlayerControllerCut on PlayerController {
  StreamCutRecovery _newCutRecovery() => StreamCutRecovery(
        reopenAt: _reopenAfterCut,
        alive: () => !_disposed,
      );

  /// Vrai quand la fin ou la panne que le moteur annonce est une coupure du
  /// flux, dont la reprise est lancée : l'écran ne doit pas enchaîner.
  bool _absorbCut() {
    final cuts = _cuts;
    if (cuts == null) return false;
    if (cuts.isRecovering) return true;
    final known = duration > Duration.zero
        ? duration
        : Duration(seconds: _knownDurationSeconds);
    if (!cuts.isCut(
      position: position,
      duration: known,
      localFile: _localFilePath != null,
    )) {
      return false;
    }
    ClientLog.error('Player: fin annoncée à ${position.inSeconds}s sur '
        '${known.inSeconds}s — flux coupé, reprise à cette seconde');
    unawaited(_recoverCut(cuts, position.inSeconds));
    return true;
  }

  /// Rouvre après une coupure, puis vérifie que la lecture repart : la
  /// réouverture se dit réussie dès que le moteur a reçu le flux, pas quand
  /// l'image défile. Un téléphone est resté ainsi treize minutes sur une image
  /// fixe, en séance, sans une ligne au journal (2026-11-29). Le rattrapage
  /// en juge comme après une recherche ; une lecture figée le presse.
  Future<void> _recoverCut(StreamCutRecovery cuts, int seconds) async {
    final watch = Stopwatch()..start();
    await cuts.recover(seconds);
    if (_disposed) return;
    debugPrint('Player: flux rouvert à ${seconds}s après la coupure '
        '(${watch.elapsedMilliseconds} ms)');
    _rescue?.noteSeek(seconds);
  }

  /// Garde [access] comme ticket de la lecture et suit qu'il tienne.
  void _adoptAccess(PlaybackAccess access) {
    _playbackAccess = access;
    unawaited(access.lost.then((_) => _onAccessLost(access)));
  }

  /// Le serveur a oublié le ticket : il a redémarré pendant la lecture, et la
  /// connexion de mpv est partie avec lui. mpv lit ce qu'il a en mémoire puis
  /// annonce une fin — seize minutes plus tard dans le journal d'un
  /// utilisateur, sur une position qui ne valait plus rien. On rouvre tout
  /// de suite, à la seconde qu'on voit maintenant.
  void _onAccessLost(PlaybackAccess access) {
    if (_disposed || !identical(_playbackAccess, access)) return;
    final cuts = _cuts;
    if (cuts == null || cuts.isRecovering) return;
    ClientLog.error('Player: ticket oublié par le serveur à '
        '${position.inSeconds}s — flux rouvert');
    unawaited(_recoverCut(cuts, position.inSeconds));
  }

  Future<bool> _reopenAfterCut(int seconds) => announced.hold(
      Duration(seconds: seconds), () => _reopenSource(seconds));

  Future<bool> _reopenSource(int seconds) async {
    final media = _media;
    final api = _apiClient;
    if (media == null || api == null || _disposed) return false;
    isSwitchingQuality = true;
    _onQualitySwitchingChanged?.call();
    // Un serveur redémarré a oublié ses tickets et ses sessions HLS : il en
    // faut un neuf. L'obtenir est aussi la preuve qu'il répond de nouveau —
    // la demande échoue tant qu'il est arrêté.
    final access = await api.openPlaybackAccess(media.id);
    if (_disposed) {
      await access.close();
      return false;
    }
    final previous = _playbackAccess;
    _adoptAccess(access);
    unawaited(previous?.close());

    if (currentQuality != null) {
      // La session est partie avec le serveur : rien à détruire.
      _hlsSessionId = null;
      await reloadHlsAtPosition(seconds);
      return _hlsSessionId != null;
    }

    _openedAtSeconds = seconds;
    _aimAudioTrack(mediaTracks, _selectedAudioIndex);
    // Un serveur revenu pendant une pause ne relance pas le film tout seul.
    await session.open(
      _directPlaySource(api, media.id),
      start: Duration(seconds: seconds),
      play: wantsPlay,
    );
    if (_disposed) return true;
    position = Duration(seconds: seconds);
    _onPositionChanged?.call();
    _reapplySelectionsAfterLoad();
    isSwitchingQuality = false;
    _onQualitySwitchingChanged?.call();
    return true;
  }
}
