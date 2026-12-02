import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../theme/app_motion.dart';
import '../../../utils/on_screen.dart';
import 'use_episode_navigation.dart';

/// Le voile noir du fondu : couvre-t-il l'image, et en combien de temps il y
/// arrive. Dessiné par `IntroFadeVeil`.
typedef IntroVeil = ({bool dark, Duration over});

/// L'image d'arrivée du saut : [target] est la seconde dont l'image couvre
/// l'écran, nul quand rien ne le couvre ; [over], le temps d'y arriver ou de
/// s'effacer. Dessinée par `SkipArrivalFlight`.
typedef IntroArrival = ({int? target, Duration over});

enum _Phase {
  /// Rien en cours : l'image et le son sont à la personne.
  idle,

  /// Le compte à rebours finit : l'image et le son s'éteignent.
  fading,

  /// Le saut est demandé et attend que le noir soit complet.
  closing,

  /// Le saut est parti, la lecture n'a pas encore atterri : le noir tient.
  landing,
}

/// L'intro (ou le récap) qui se passe s'éteint avant le saut : l'image au
/// noir, le son au silence, sur la fin du compte à rebours ou, pastille
/// pressée, en un fondu court. Le saut ne part que sur du noir complet, et
/// tout revient sur la vraie image d'arrivée, quand la lecture y défile.
/// Voir `docs/adr/2026-12-01-fytroz-l-intro-s-eteint-avant-le-saut.md`.
///
/// Quand l'image exacte de l'arrivée est prête ([hasArrival]), c'est elle qui
/// couvre la vidéo à la place du noir : elle s'ouvre de la pastille à tout
/// l'écran, le saut part dessous, et elle s'efface sur la lecture qui défile.
/// Seul le son s'éteint alors. Voir
/// `docs/adr/2026-12-01-fytroz-l-image-d-arrivee-sort-de-la-pastille.md`.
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
    this.hasArrival,
    this.waiting,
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

  /// L'image exacte de cette cible est prête et la pastille la montre : le
  /// saut se couvre d'elle au lieu du noir. Nul : toujours le noir.
  final bool Function(Duration target)? hasArrival;

  /// Le moteur attend encore son image (tampon, recherche). Tant qu'il le
  /// dit, l'écran reste couvert : rendu plus tôt, il montrait l'anneau
  /// d'attente le temps d'un fondu, sur le film qui reprenait.
  final bool Function()? waiting;

  /// La part du compte à rebours qui s'éteint : ses deux dernières secondes.
  static const Duration window = Duration(seconds: 2);

  /// De combien le noir et le silence devancent le saut, à l'heure du compte à
  /// rebours. Plus que [painted] : il doit partir d'un noir complet.
  static const Duration lead = Duration(milliseconds: 300);

  /// L'écart entre deux réglages du son. Une trentaine d'appels au moteur pour
  /// tout le fondu : assez pour ne pas entendre de marches, sans rafale.
  static const Duration step = Duration(milliseconds: 60);

  /// Le retour de l'image et du son, après un saut comme après une
  /// interruption.
  static const Duration back = AppMotion.emphasis;

  /// Le temps de s'éteindre quand le saut est demandé avant que l'image ne
  /// soit noire : la pastille pressée, ou un fondu interrompu en route.
  static const Duration closing = AppMotion.standard;

  /// Le temps que l'image d'arrivée met à grandir, de la pastille à tout
  /// l'écran. Elle part au saut, et la recherche ne part qu'ensuite : elle ne
  /// se voit pas.
  static const Duration opening = AppMotion.reveal;

  /// Ce qu'on laisse au voile, sa durée écoulée, pour que son dernier noir
  /// soit à l'écran. Son animation part à l'image qui suit la demande, donc
  /// finit après la minuterie : sans cette marge, un saut rapide montrait son
  /// arrivée sous un voile encore translucide.
  static const Duration painted = Duration(milliseconds: 50);

  /// Passé ce délai sans atterrir, tout est rendu. Une session HLS reconstruite
  /// prend 3 à 6 s ; au-delà, mieux vaut une image en retard qu'un écran noir.
  static const Duration landingLimit = Duration(seconds: 6);

  /// Ce que la lecture peut encore avancer dans le passage après le saut. Plus
  /// loin, le saut n'a pas pris : elle joue toujours l'intro.
  static const Duration strandedAfter = Duration(seconds: 3);

  /// Ce que l'horloge doit avoir défilé à l'arrivée pour que son image soit à
  /// l'écran. Quelques millisecondes ne suffisent pas : mpv annonce la cible,
  /// puis la position de sa première image, et un `<video>` se recale sur son
  /// image clé, avant d'avoir rien montré.
  static const Duration playedOn = Duration(milliseconds: 100);

  /// Deux positions plus écartées que ça ne se suivent pas : entre les deux,
  /// la lecture a sauté.
  static const Duration _leap = Duration(seconds: 1);

  /// Un saut parti plus loin en arrière que ça n'est plus le nôtre.
  static const Duration _elsewhere = Duration(seconds: 2);

  static const IntroVeil _clear = (dark: false, over: Duration.zero);
  static const IntroArrival _away = (target: null, over: Duration.zero);

  final ValueNotifier<IntroVeil> _veil = ValueNotifier<IntroVeil>(_clear);
  ValueListenable<IntroVeil> get veil => _veil;

  final ValueNotifier<IntroArrival> _arrival =
      ValueNotifier<IntroArrival>(_away);
  ValueListenable<IntroArrival> get arrival => _arrival;

  /// Un saut est en cours derrière le noir : rien ne se propose tant que
  /// l'image d'arrivée n'est pas là. Sans cela l'intro qui suit un récap
  /// armait son compte à rebours sur la cible annoncée, avant d'y être.
  bool get holdsScreen =>
      _phase == _Phase.closing || _phase == _Phase.landing;

  /// Le saut est demandé et attend son noir. La pastille est déjà rangée : le
  /// second clic d'un double clic tombe sur l'image, et ne doit ni mettre en
  /// pause ni annuler ce que le premier vient de demander.
  bool get awaitsBlack => _phase == _Phase.closing;

  _Phase _phase = _Phase.idle;
  double _gain = 1;
  bool _disposed = false;

  /// Le fondu de ce compte à rebours a été interrompu : il ne repart pas tant
  /// qu'un autre ne commence pas.
  bool _spent = false;

  /// Le voile a fini de se fermer, ou l'image d'arrivée de s'ouvrir : la
  /// vidéo est couverte, et cela se voit à l'écran.
  bool _black = false;

  /// L'image d'arrivée s'ouvre, ou couvre déjà l'écran.
  bool _opened = false;

  Timer? _ramp;
  Timer? _guard;
  Timer? _dusk;

  /// Le saut qui attend le noir : `true` quand il peut partir, `false` s'il
  /// n'a plus lieu d'être.
  Completer<bool>? _departure;

  /// Où la lecture en était au départ du saut, et où il va.
  Duration _from = Duration.zero;
  Duration _target = Duration.zero;

  /// La dernière position rapportée, et celle d'où la lecture défile une fois
  /// sortie du passage (nul tant qu'elle y est).
  Duration _last = Duration.zero;
  Duration? _landedAt;

  bool get _canFade => AppForeground.isVisible && mayFade();

  /// Le compte à rebours vient de bouger : démarré, d'une seconde de moins,
  /// mis en attente sous la souris, gelé, rangé.
  void follow(EpisodeNavigationController? nav) {
    // Le saut est demandé : seul l'atterrissage, ou sa garde, rend l'image.
    if (_disposed || holdsScreen) return;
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
    if (_phase != _Phase.idle || _spent || !_canFade) return;

    final left = Duration(seconds: nav.introCountdownSeconds);
    if (_arrivalFor(Duration(seconds: nav.introSkipTarget))) {
      // L'image garde sa lumière jusqu'au bout : seul le son s'éteint. Au
      // saut, l'image d'arrivée grandit depuis la pastille ([beginSkip]).
      _phase = _Phase.fading;
      _rampTo(0, left);
      _arm(left + const Duration(seconds: 1));
      return;
    }
    final over = left - lead;
    if (over <= Duration.zero) return;
    _phase = _Phase.fading;
    _darken(over);
    // Le saut doit être parti une seconde après l'heure dite. Sinon le compte
    // à rebours est mort sans le dire, et personne d'autre ne rendrait rien.
    _arm(left + const Duration(seconds: 1));
  }

  /// Le saut vers [target] est demandé, par le compte à rebours ou par la
  /// pastille pressée. Répond quand il peut partir : tout de suite si l'image
  /// est déjà noire, sinon quand l'écran est couvert, par l'image d'arrivée
  /// qui grandit depuis la pastille ([opening]) ou par un fondu court au noir.
  /// L'écran reste couvert jusqu'à l'atterrissage.
  ///
  /// Répond non quand autre chose a pris la lecture pendant ce fondu (une
  /// recherche, une pause, l'épisode suivant, la sortie) : le saut est annulé.
  /// Là où rien ne s'éteint (animations réduites, petite fenêtre, pause), il
  /// part aussitôt et coupe.
  Future<bool> beginSkip(Duration target) {
    if (_disposed) return Future<bool>.value(false);
    if (_phase == _Phase.idle && !_canFade) return Future<bool>.value(true);
    // Un saut qui attendait encore cède sa place.
    _depart(false);
    _target = target;
    if (_black) {
      _takeOff();
      return Future<bool>.value(true);
    }
    _phase = _Phase.closing;
    _arm(landingLimit);
    if (_opened) {
      // L'image d'arrivée s'ouvre déjà : le saut part quand elle couvre
      // l'écran.
    } else if (!_veil.value.dark && _arrivalFor(target)) {
      _rampTo(0, opening);
      _open(target);
    } else {
      _darken(closing);
    }
    final departure = Completer<bool>();
    _departure = departure;
    return departure.future;
  }

  /// La lecture rapporte une position.
  ///
  /// Être hors du passage ne suffit pas pour avoir atterri : une session HLS
  /// qui se reconstruit annonce la cible des secondes avant d'y être, et des
  /// positions d'avant le saut peuvent encore suivre cette annonce. Il faut
  /// que l'horloge y défile sans à-coup, de [playedOn] : c'est le seul signe
  /// d'une image que tous les moteurs ont en commun.
  void notePosition(Duration now) {
    if (_disposed || _phase != _Phase.landing) return;
    final leapt = (now - _last).abs() > _leap;
    _last = now;
    if (leapt) {
      final out = now >= _target ||
          now < _from - _elsewhere ||
          now > _from + strandedAfter;
      _landedAt = out ? now : null;
      return;
    }
    final landedAt = _landedAt;
    if (landedAt == null) {
      if (now >= _target) {
        _landedAt = now;
      } else if (now - _from > strandedAfter) {
        interrupt();
      }
      return;
    }
    if (now < landedAt) {
      _landedAt = now;
    } else if (now - landedAt >= playedOn && !(waiting?.call() ?? false)) {
      _giveBack();
    }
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
    _arrival.value = _away;
    if (_gain < 1) _apply(1);
  }

  void dispose() {
    if (_disposed) return;
    cut();
    _disposed = true;
    AppForeground.visible.removeListener(_onForeground);
    _veil.dispose();
    _arrival.dispose();
  }

  void _onForeground() {
    if (AppForeground.isVisible) return;
    // Plus personne ne regarde : le saut qui attendait le noir part sans lui.
    _depart(true);
    cut();
  }

  /// Ferme le voile et le son en [over]. Le saut qui l'attend part dès que ce
  /// noir est à l'écran.
  void _darken(Duration over) {
    _veil.value = (dark: true, over: over);
    _rampTo(0, over);
    _dusk?.cancel();
    _dusk = Timer(over + painted, _onCovered);
  }

  bool _arrivalFor(Duration target) => hasArrival?.call(target) ?? false;

  /// Ouvre l'image d'arrivée de [target], de la pastille à tout l'écran. Le
  /// saut qui l'attend part dès qu'elle le couvre.
  void _open(Duration target) {
    _opened = true;
    _arrival.value = (target: target.inSeconds, over: opening);
    _dusk?.cancel();
    _dusk = Timer(opening + painted, _onCovered);
  }

  /// La vidéo est couverte, par le noir ou par l'image d'arrivée.
  void _onCovered() {
    _dusk = null;
    _black = true;
    if (_phase != _Phase.closing) return;
    _takeOff();
    _depart(true);
  }

  /// Le saut part : à la lecture, maintenant, de dire où elle se pose.
  void _takeOff() {
    _phase = _Phase.landing;
    _from = position();
    _last = _from;
    _landedAt = null;
    _arm(landingLimit);
  }

  void _depart(bool go) {
    final departure = _departure;
    _departure = null;
    departure?.complete(go);
  }

  void _giveBack() {
    _settle();
    _veil.value = (dark: false, over: back);
    _arrival.value = (target: null, over: back);
    _rampTo(1, back);
  }

  /// Plus rien en cours, plus rien à attendre.
  void _settle() {
    _phase = _Phase.idle;
    _black = false;
    _opened = false;
    _guard?.cancel();
    _guard = null;
    _dusk?.cancel();
    _dusk = null;
    _depart(false);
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
