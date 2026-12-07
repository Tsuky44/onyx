/// Le débit d'un téléchargement, lissé pour se lire.
///
/// Les octets arrivent par paquets irréguliers : un débit calculé entre deux
/// paquets saute d'un chiffre à l'autre plusieurs fois par seconde. Celui-ci
/// se mesure par fenêtres d'au moins [window], et chaque fenêtre ne pèse que
/// pour une part dans le chiffre affiché.
class DownloadSpeedMeter {
  DownloadSpeedMeter({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// La plus courte fenêtre de mesure.
  static const Duration window = Duration(milliseconds: 500);

  /// Le poids de la dernière fenêtre dans le débit affiché.
  static const double _weight = 0.35;

  DateTime? _since;
  int _bytesAtStart = 0;
  double? _bytesPerSecond;

  /// Octets par seconde, null tant qu'aucune fenêtre n'est complète.
  double? get bytesPerSecond => _bytesPerSecond;

  /// Note que [received] octets sont arrivés depuis le début. Rend vrai quand
  /// le débit vient de changer.
  bool add(int received) {
    final now = _now();
    final since = _since;
    // Un compteur qui recule : le téléchargement a repris de zéro.
    if (since == null || received < _bytesAtStart) {
      _since = now;
      _bytesAtStart = received;
      return false;
    }
    final elapsed = now.difference(since);
    if (elapsed < window) return false;
    final measured =
        (received - _bytesAtStart) * 1000000 / elapsed.inMicroseconds;
    final previous = _bytesPerSecond;
    _bytesPerSecond = previous == null
        ? measured
        : previous + (measured - previous) * _weight;
    _since = now;
    _bytesAtStart = received;
    return true;
  }

  /// Le temps qu'il reste à ce débit, null s'il n'est pas connu.
  Duration? remaining(int received, int total) {
    final speed = _bytesPerSecond;
    if (speed == null || speed <= 0 || total <= received) return null;
    return Duration(seconds: ((total - received) / speed).ceil());
  }

  /// Un nouvel essai repart sans passé.
  void reset() {
    _since = null;
    _bytesAtStart = 0;
    _bytesPerSecond = null;
  }
}
