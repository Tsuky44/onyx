/// Un tampon vide qui ne se remplit plus, en pleine lecture.
///
/// Signalé sur une Apple TV (2026-12-25) : au bout d'un long moment, l'anneau
/// se pose, puis le film s'arrête et ne repart pas. `PlaybackRescue` ne veille
/// sur un tampon qu'après une recherche, `FrozenClock` ne juge qu'un moteur qui
/// se dit en lecture, et `StreamCutRecovery` attend que le moteur annonce une
/// fin ou une panne. Une source qui se tait sans rien annoncer n'était donc
/// rattrapée par personne.
///
/// La règle : un relevé par seconde. Tant que la lecture est voulue et en
/// tampon ([starving]), [patience] relevés sans que la position ni la réserve
/// n'aient avancé font une source muette. Une ligne lente, dont la réserve
/// grossit même peu, n'en est pas une : la rouvrir jetterait ce qu'elle a reçu.
class StarvedPlayback {
  StarvedPlayback({
    required this.starving,
    required this.positionMs,
    required this.aheadMs,
    required this.onStarved,
    this.patience = 20,
    this.minProgressMs = 250,
  });

  /// La lecture est voulue, en tampon, et personne d'autre ne s'en occupe.
  final bool Function() starving;

  final int Function() positionMs;

  /// L'avance en mémoire devant la position.
  final int Function() aheadMs;

  /// La source est muette depuis tant de secondes. Appelé une fois, puis de
  /// nouveau après [patience] relevés si rien n'a bougé.
  final void Function(int seconds) onStarved;

  /// AetherEngine se donne vingt secondes de silence avant de rouvrir sa
  /// connexion de lui-même, comptées depuis le dernier octet, donc avant que
  /// la réserve ne soit vide : il a toujours eu sa chance le premier.
  final int patience;

  /// Ce qui compte comme du nouveau, sur la position ou sur la réserve.
  final int minProgressMs;

  int? _position;
  int _ahead = 0;
  int _still = 0;

  void sample() {
    if (!starving()) {
      _position = null;
      return;
    }
    final position = positionMs();
    final ahead = aheadMs();
    final anchor = _position;
    if (anchor == null ||
        (position - anchor).abs() >= minProgressMs ||
        ahead - _ahead >= minProgressMs) {
      _position = position;
      _ahead = ahead;
      _still = 0;
      return;
    }
    if (++_still < patience) return;
    _position = null;
    onStarved(patience);
  }
}
