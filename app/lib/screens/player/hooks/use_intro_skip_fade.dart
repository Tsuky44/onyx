import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../theme/app_motion.dart';
import '../../../utils/on_screen.dart';
import 'use_episode_navigation.dart';

/// Le voile noir du fondu : couvre-t-il l'image, et en combien de temps il y
/// arrive. Dessiné par `IntroFadeVeil`.
typedef IntroVeil = ({bool dark, Duration over});

enum _Phase {
  /// Rien en cours : l'image et le son sont à la personne.
  idle,

  /// Le compte à rebours finit : l'image et le son s'éteignent.
  fading,

  /// Le saut est parti, la lecture n'a pas encore atterri : le noir tient.
  landing,
}

/// L'intro (ou le récap) qui se passe d'elle-même s'éteint avant le saut :
/// l'image au noir, le son au silence, sur la fin du compte à rebours. L'image
/// d'arrivée s'ouvre sur ce noir, et tout revient quand la lecture a atterri.
/// Voir `docs/adr/2026-12-01-fytroz-l-intro-s-eteint-avant-le-saut.md`.
///
/// Le fondu suit le compte à rebours, il ne le tient pas : le saut reste celui
/// d'[EpisodeNavigationController]. Ce qu'il doit à la personne, en revanche,
/// est à lui : tout ce qui interrompt rend l'image et le son, et une garde de
/// temps les rend quoi qu'il arrive. Il ne connaît que le gain du moteur,
/// jamais son volume.
class IntroSkipFade {
  IntroSkipFade({
    required this.setGain,
    required this.position,
    required this.mayFade,
  }) {
    AppForeground.visible.addListener(_onForeground);
  }

  /// Le gain du moteur, de 0 (silence) à 1 (le volume de la personne).
  final Future<void> Function(double gain) setGain;

  /// Où en est la lecture, en position absolue dans le média.
  final Duration Function() position;

  /// Relu au moment d'éteindre : le film joue, il est à l'écran, et le système
  /// ne demande pas de réduire les animations.
  final bool Function() mayFade;

  /// La part du compte à rebours qui s'éteint : ses deux dernières secondes.
  static const Duration window = Duration(seconds: 2);

  /// De combien le noir et le silence devancent le saut. Plus que l'avance de
  /// l'arrivée, qui s'ouvre dans les derniers 4 % du compte à rebours : elle
  /// doit s'ouvrir sur du noir.
  static const Duration lead = Duration(milliseconds: 300);

  /// L'écart entre deux réglages du son. Une trentaine d'appels au moteur pour
  /// tout le fondu : assez pour ne pas entendre de marches, sans rafale.
  static const Duration step = Duration(milliseconds: 60);

  /// Le retour de l'image et du son, après un saut comme après une
  /// interruption.
  static const Duration back = AppMotion.emphasis;

  /// Le temps que le noir tient au moins après le saut : celui que l'arrivée
  /// met à couvrir l'écran. Plus court, le film se verrait autour d'elle.
  static const Duration minHold = AppMotion.reveal;

  /// Passé ce délai sans atterrir, tout est rendu. Une session HLS reconstruite
  /// prend 3 à 6 s ; au-delà, mieux vaut une image en retard qu'un écran noir.
  static const Duration landingLimit = Duration(seconds: 6);

  /// Ce que la lecture peut encore avancer dans le passage après le saut. Plus
  /// loin, le saut n'a pas pris : elle joue toujours l'intro.
  static const Duration strandedAfter = Duration(seconds: 3);

  /// Un moteur qui cherche au point-clé atterrit un peu avant la cible.
  static const Duration _landingTolerance = Duration(milliseconds: 1500);

  /// Un saut parti plus loin en arrière que ça n'est plus le nôtre.
  static const Duration _elsewhere = Duration(seconds: 2);

  static const IntroVeil _clear = (dark: false, over: Duration.zero);

  final ValueNotifier<IntroVeil> _veil = ValueNotifier<IntroVeil>(_clear);
  ValueListenable<IntroVeil> get veil => _veil;

  _Phase _phase = _Phase.idle;
  double _gain = 1;
  bool _disposed = false;

  /// Le fondu de ce compte à rebours a été interrompu : il ne repart pas tant
  /// qu'un autre ne commence pas.
  bool _spent = false;

  Timer? _ramp;
  Timer? _guard;
  Timer? _hold;

  Duration _from = Duration.zero;
  Duration _target = Duration.zero;
  Duration? _outAt;
  bool _landed = false;
  bool _mayReturn = false;

  /// Le compte à rebours vient de bouger : démarré, d'une seconde de moins,
  /// mis en attente sous la souris, gelé, rangé.
  void follow(EpisodeNavigationController? nav) {
    // Le saut est parti : seul l'atterrissage, ou sa garde, rend l'image.
    if (_disposed || _phase == _Phase.landing) return;
    if (nav == null ||
        !nav.showSkipIntro ||
        nav.introAutoSkipCountdown == null ||
        nav.introAutoSkipHeld ||
        nav.introCountdownSeconds > window.inSeconds) {
      // Un compte à rebours neuf a droit à son fondu.
      _spent = false;
      if (_phase == _Phase.fading) _giveBack();
      return;
    }
    if (_phase != _Phase.idle || _spent) return;
    if (!AppForeground.isVisible || !mayFade()) return;

    final left = Duration(seconds: nav.introCountdownSeconds);
    final over = left - lead;
    if (over <= Duration.zero) return;
    _phase = _Phase.fading;
    _veil.value = (dark: true, over: over);
    _rampTo(0, over);
    // Le saut doit être parti une seconde après l'heure dite. Sinon le compte
    // à rebours est mort sans le dire, et personne d'autre ne rendrait rien.
    _arm(left + const Duration(seconds: 1));
  }

  /// Le saut part vers [target], de lui-même ou par la pastille pressée. Un
  /// fondu en cours va au bout, et le noir tient jusqu'à l'atterrissage. Sans
  /// fondu en cours, le saut coupe comme avant.
  void beginSkip(Duration target) {
    if (_disposed || _phase != _Phase.fading) return;
    _phase = _Phase.landing;
    _from = position();
    _target = target;
    _outAt = null;
    _landed = false;
    _mayReturn = false;
    _hold?.cancel();
    _hold = Timer(minHold, () {
      _mayReturn = true;
      if (_landed) _giveBack();
    });
    _arm(landingLimit);
  }

  /// La lecture rapporte une position.
  ///
  /// Être hors du passage ne suffit pas pour avoir atterri : une session HLS
  /// qui se reconstruit annonce la cible des secondes avant d'y être. Il faut
  /// que l'horloge y avance.
  void notePosition(Duration now) {
    if (_disposed || _phase != _Phase.landing || _landed) return;
    final out = now >= _target - _landingTolerance || now < _from - _elsewhere;
    if (!out) {
      if (now - _from > strandedAfter) interrupt();
      return;
    }
    final first = _outAt;
    if (first == null || now <= first) {
      _outAt = now;
      return;
    }
    _landed = true;
    if (_mayReturn) _giveBack();
  }

  /// Quelque chose passe avant le fondu : une pause, une recherche, un doigt
  /// sur la barre, une panne, un saut refusé. L'image et le son reviennent en
  /// fondu court, et ce compte à rebours n'éteint plus rien.
  void interrupt() {
    if (_disposed || _phase == _Phase.idle) return;
    _spent = true;
    _giveBack();
  }

  /// Rend tout à l'instant : l'écran s'en va, l'app passe en arrière-plan, où
  /// les minuteries peuvent se figer en plein retour.
  void cut() {
    if (_disposed) return;
    if (_phase != _Phase.idle) _spent = true;
    _settle();
    _ramp?.cancel();
    _ramp = null;
    _veil.value = _clear;
    if (_gain < 1) _apply(1);
  }

  void dispose() {
    if (_disposed) return;
    cut();
    _disposed = true;
    AppForeground.visible.removeListener(_onForeground);
    _veil.dispose();
  }

  void _onForeground() {
    if (!AppForeground.isVisible) cut();
  }

  void _giveBack() {
    _settle();
    _veil.value = (dark: false, over: back);
    _rampTo(1, back);
  }

  /// Plus rien en cours, plus rien à attendre.
  void _settle() {
    _phase = _Phase.idle;
    _guard?.cancel();
    _guard = null;
    _hold?.cancel();
    _hold = null;
  }

  void _arm(Duration limit) {
    _guard?.cancel();
    _guard = Timer(limit, interrupt);
  }

  /// Mène le gain à [target] par petits pas. Compté en pas et non à la
  /// montre : le dernier pose toujours la valeur exacte.
  void _rampTo(double target, Duration over) {
    _ramp?.cancel();
    _ramp = null;
    final from = _gain;
    if (from == target) return;
    final steps = math.max(1, over.inMilliseconds ~/ step.inMilliseconds);
    var taken = 0;
    _ramp = Timer.periodic(step, (timer) {
      taken++;
      if (taken >= steps) {
        timer.cancel();
        _apply(target);
        return;
      }
      final done = AppMotion.revealFade.transform(taken / steps);
      _apply(from + (target - from) * done);
    });
  }

  void _apply(double gain) {
    _gain = gain;
    unawaited(Future<void>.sync(() => setGain(gain)).catchError((Object e) {
      // Un moteur qui refuse garde son volume : l'image s'éteint seule.
      debugPrint('Player: gain refusé pendant le fondu: $e');
    }));
  }
}
