import 'package:flutter/foundation.dart';

/// Le volume que la personne a choisi et le gain d'un fondu, tenus à part.
///
/// Le moteur ne connaît qu'un volume : le produit des deux. Tout le reste de
/// l'app (le curseur, la coupure du son, l'épisode suivant qui hérite du
/// volume) lit [chosen], que le fondu ne change jamais. Voir
/// `docs/adr/2026-12-01-fytroz-l-intro-s-eteint-avant-le-saut.md`.
class GainedVolume {
  /// [apply] porte un volume (0 à 100) au moteur. [read] relit celui du moteur
  /// quand il le tient lui-même : l'instance mpv est mise en commun et garde
  /// son volume d'une lecture à l'autre. Sans [read], la lecture part à 100.
  GainedVolume({required this.apply, this.read});

  final Future<void> Function(double volume) apply;
  final double Function()? read;

  double? _chosen;
  double _gain = 1;

  /// Le volume choisi, jamais celui que le fondu a posé sur le moteur.
  ///
  /// Après un premier fondu il reste retenu ici, même le gain revenu à 1 : le
  /// moteur rapporte son volume en retard, et un épisode suivant lancé juste
  /// derrière aurait hérité d'un son encore éteint.
  double get chosen => _chosen ?? read?.call() ?? 100.0;

  Future<void> choose(double volume) {
    if (read == null || _chosen != null) _chosen = volume;
    return apply(volume * _gain);
  }

  /// Pose le gain (0 à 1) par-dessus le volume choisi.
  Future<void> fade(double gain) async {
    final volume = chosen;
    _chosen = volume;
    _gain = gain.clamp(0.0, 1.0);
    // Son coupé : il n'y a rien à éteindre, ni d'appel à faire au moteur.
    if (volume <= 0) return;
    await apply(volume * _gain);
  }

  /// Rend au moteur le volume choisi avant de s'en séparer : une instance mise
  /// en commun en plein fondu jouerait le film suivant en sourdine.
  Future<void> restore() async {
    if (_gain >= 1) return;
    try {
      await fade(1);
    } catch (e) {
      debugPrint('Player: volume non rendu après un fondu: $e');
    }
  }
}
