import '../models/server_activity.dart';
import 'monotonic.dart';

/// Où en est une lecture qui se déroule ailleurs, à chaque instant.
///
/// Le serveur dit la position à l'instant de sa réponse et le rythme auquel
/// elle avance ([LivePosition]) ; l'horloge compte depuis la réception, sans
/// jamais comparer l'heure de deux appareils. Sans rythme annoncé (serveur ou
/// lecteur plus ancien), elle rend la position du dernier signal et n'invente
/// rien.
///
/// Ce qu'elle montre ne recule que pour un vrai saut arrière. Un recalage sur
/// une position un peu plus basse (le temps qu'une pause arrive jusqu'ici) la
/// fait patienter, puis repartir quand la lecture l'a rejointe.
class LivePlaybackClock {
  LivePlaybackClock({Duration Function()? clock})
      : _clock = clock ?? monotonicNow;

  final Duration Function() _clock;

  /// L'avance qu'une pause peut laisser : le temps que le signal du lecteur
  /// arrive au serveur, puis ici. Au-delà, ce qu'on montrait était faux (un
  /// appareil resté muet), et le garder pendant toute la pause le serait aussi.
  static const pauseSlack = Duration(seconds: 3);

  NowPlayingSession? _session;
  Duration _base = Duration.zero;
  Duration _at = Duration.zero;
  Duration _end = Duration.zero;
  Duration _floor = Duration.zero;
  double _rate = 0;
  bool _linked = false;

  /// Prend en compte ce que le serveur dit de [session], reçu à [receivedAt]
  /// sur cette même horloge. À rappeler avec la même [session] quand seul
  /// [linked] change : le serveur ne répond plus, l'écran n'est plus vu.
  void update(
    NowPlayingSession session, {
    required Duration receivedAt,
    required bool linked,
  }) {
    final previous = _session;
    final shown = position;
    if (identical(previous, session)) {
      if (linked == _linked) return;
      _base = _raw;
      _at = _clock();
      _linked = linked;
      return;
    }

    final live = session.live;
    _session = session;
    _linked = linked;
    _end = Duration(seconds: session.durationSeconds);
    _rate = session.silent ? 0 : live?.rate ?? 0;
    _base = live?.position ?? Duration(seconds: session.positionSeconds);
    _at = receivedAt;
    _floor = Duration.zero;

    final last = previous?.live;
    if (live == null || last == null || previous == null) return;
    if (previous.sessionId != session.sessionId ||
        previous.mediaId != session.mediaId ||
        last.jump != live.jump) {
      return;
    }
    final back = shown - position;
    if (back <= Duration.zero) return;
    if (session.paused && back > pauseSlack) return;
    _floor = shown;
  }

  Duration get _raw =>
      running ? _base + (_clock() - _at) * _rate : _base;

  /// La position avance d'elle-même, en ce moment.
  bool get running => _linked && _rate > 0;

  Duration get position {
    var now = _raw;
    if (now < _floor) now = _floor;
    if (_end > Duration.zero && now > _end) now = _end;
    return now.isNegative ? Duration.zero : now;
  }

  /// Le temps avant que la seconde affichée change. Null quand rien n'avance :
  /// il n'y a alors aucune raison de se réveiller.
  Duration? get untilNextSecond {
    if (!running) return null;
    final shown = position;
    if (_end > Duration.zero && shown >= _end) return null;
    final next = Duration(seconds: shown.inSeconds + 1);
    final wait = (next - _raw) * (1 / _rate);
    return wait < _minimumWait ? _minimumWait : wait;
  }

  /// Une minuterie part parfois un rien trop tôt : sans ce plancher, la même
  /// seconde se redessinerait plusieurs fois de suite.
  static const _minimumWait = Duration(milliseconds: 20);
}
