import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/models.dart';
import '../../../services/playback_access.dart';
import '../playback/engine_standby.dart';
import '../playback/playback_session.dart';

/// Le média suivant, avancé pendant le générique : son ticket, ses pistes, et
/// ce que le moteur a pu prendre ([EngineStandby]).
///
/// Il change de mains une fois, vers le lecteur qui l'ouvre. Chaque morceau se
/// prend séparément ; [discard] rend ceux que personne n'a pris, et peut donc
/// toujours être appelé.
class PreparedPlayback {
  PreparedPlayback({
    required this.mediaId,
    required this.accountId,
    required this.access,
    required this.tracks,
  }) {
    access?.then((lease) {
      if (_discarded) {
        unawaited(lease.close());
        return;
      }
      // Le serveur a redémarré : ni le ticket ni le flux ouvert ne valent plus.
      unawaited(lease.lost.then((_) {
        if (!_accessTaken) discard();
      }));
    }).ignore();
    tracks.ignore();
  }

  final int mediaId;
  final String? accountId;

  /// Null pour un fichier téléchargé, qui n'en a pas besoin.
  final Future<PlaybackAccess>? access;
  final Future<MediaTracks?> tracks;

  EngineStandby? _engine;
  bool _opened = false;
  bool _accessTaken = false;
  bool _sessionTaken = false;
  bool _discarded = false;

  bool get isDiscarded => _discarded;

  /// Confie [engine] à cette préparation, qui l'ouvre sur [url]. Un échec ne
  /// coûte que l'avance : la lecture s'ouvrira comme d'habitude.
  Future<void> openWith(EngineStandby engine, String url,
      {required List<String> audioPriorities}) async {
    if (_discarded) return;
    _engine = engine;
    try {
      await engine.open(url, audioPriorities: audioPriorities);
      _opened = true;
    } catch (e) {
      debugPrint('Player: épisode suivant non préchargé: '
          '${redactPlaybackDiagnostic(e)}');
      if (!_sessionTaken) await _releaseEngine();
    }
  }

  bool matches(int mediaId, String? accountId) =>
      !_discarded && this.mediaId == mediaId && this.accountId == accountId;

  /// Le moteur déjà ouvert, s'il a vraiment lu le fichier. Un moteur encore en
  /// route est rendu : le suivant repart de zéro plutôt que de l'attendre.
  PlaybackSession? takeSession() {
    final session = _engine?.session;
    if (session == null || _discarded || _sessionTaken) return null;
    if (!_opened || session.duration <= Duration.zero) {
      unawaited(_releaseEngine());
      return null;
    }
    _sessionTaken = true;
    return session;
  }

  bool get sessionTaken => _sessionTaken;

  Future<void> promote() => _engine?.promote() ?? Future.value();

  /// Le ticket, ou null s'il n'y en a pas de bon à prendre.
  Future<PlaybackAccess>? takeAccess() {
    if (_discarded || _accessTaken) return null;
    _accessTaken = true;
    return access;
  }

  void discard() {
    if (_discarded) return;
    _discarded = true;
    if (!_accessTaken) access?.then((lease) => lease.close()).ignore();
    if (!_sessionTaken) unawaited(_releaseEngine());
  }

  Future<void> _releaseEngine() async {
    final engine = _engine;
    _engine = null;
    try {
      await engine?.discard();
    } catch (e) {
      debugPrint('Player: préchargement non rendu: $e');
    }
  }
}

/// Ce qui est préparé derrière la lecture en cours : rien, ou un seul média.
class NextPlaybackStandby {
  PreparedPlayback? _held;

  /// Tient [mediaId] prêt, ou rien si null (l'épisode est revenu avant son
  /// générique). Rappelé à chaque position : ne refait rien pour le même.
  void follow(int? mediaId, PreparedPlayback Function(int mediaId) prepare) {
    if (_held?.mediaId == mediaId) return;
    dispose();
    if (mediaId != null) _held = prepare(mediaId);
  }

  bool get isHolding => _held != null;

  /// La préparation de [mediaId], à rendre par qui la prend. Celle d'un autre
  /// média est abandonnée.
  PreparedPlayback? take(int mediaId) {
    final held = _held;
    _held = null;
    if (held == null || held.isDiscarded) return null;
    if (held.mediaId == mediaId) return held;
    held.discard();
    return null;
  }

  void dispose() {
    _held?.discard();
    _held = null;
  }
}
