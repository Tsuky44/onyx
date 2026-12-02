import '../../../utils/monotonic.dart';

/// La position que le lecteur annonce au serveur pendant qu'il rouvre sa
/// source : celle où il va, et non celles que le moteur rapporte entre-temps.
///
/// Un changement de source fait défiler des positions fausses. L'ancienne
/// session HLS parle encore, lue sans son décalage ; mpv annonce 0:00 en
/// vidant l'ancien média ; AetherEngine rend la main avant d'avoir chargé et
/// rapporte l'horloge d'avant. Envoyées, elles montraient un saut arrière sur
/// le tableau de bord, faussaient « Reprendre » et s'écrivaient dans
/// l'historique.
///
/// Le point annoncé tient donc jusqu'à ce que le moteur y soit vraiment :
/// [begin] à la demande, [settle] quand l'ouverture a rendu la main, puis la
/// première position proche qui bouge.
class AnnouncedPosition {
  AnnouncedPosition({Duration Function()? clock})
      : _clock = clock ?? monotonicNow;

  final Duration Function() _clock;

  /// Le moteur a atterri quand sa position est à moins de cet écart : une
  /// reprise tombe sur l'image clé qui précède le point.
  static const landing = Duration(seconds: 10);

  /// Passé ce temps, ce que dit le moteur est la vérité, si surprenante
  /// soit-elle : une ouverture qui n'aboutit pas ne fige pas la position.
  static const limit = Duration(seconds: 30);

  Duration? _held;
  Duration? _settlesBefore;

  /// Le lecteur va à [position] : elle s'annonce dès maintenant.
  void begin(Duration position) {
    _held = position;
    _settlesBefore = null;
  }

  /// L'ouverture a rendu la main : la prochaine position proche fait foi.
  void settle() {
    if (_held != null) _settlesBefore = _clock() + limit;
  }

  /// L'ouverture n'a pas eu lieu : le moteur est resté où il était.
  void release() {
    _held = null;
    _settlesBefore = null;
  }

  /// Une recherche pendant l'ouverture : c'est là qu'on va désormais.
  void retarget(Duration position) {
    if (_held != null) _held = position;
  }

  /// Tient [position] pendant [reopen]. Une ouverture qui échoue la relâche.
  Future<T> hold<T>(Duration position, Future<T> Function() reopen) async {
    begin(position);
    try {
      final result = await reopen();
      settle();
      return result;
    } catch (_) {
      release();
      rethrow;
    }
  }

  /// La position à annoncer, quand le moteur rapporte [position].
  Duration of(Duration position) {
    final held = _held;
    if (held == null) return position;
    final until = _settlesBefore;
    if (until == null) return held;
    final gap = position - held;
    // Le contrôleur pose lui-même la cible en rouvrant : égale au point tenu,
    // une position ne prouve pas que le moteur y soit.
    final landed =
        gap != Duration.zero && gap > -landing && gap < landing;
    if (!landed && _clock() < until) return held;
    release();
    return position;
  }
}
