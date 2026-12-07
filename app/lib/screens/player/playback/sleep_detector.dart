/// Reconnaît qu'un appareil vient de dormir : un Mac qu'on a refermé, une
/// Fire TV qui s'est endormie avec le lecteur ouvert.
///
/// Aucun évènement ne le dit sur toutes les plateformes, et l'app ne quitte
/// même pas l'écran : elle est gelée telle quelle, puis repart. Les minuteries
/// de Dart suivent une horloge qui s'arrête pendant la veille ; l'heure du
/// mur, elle, a continué. Un écart entre deux relevés bien plus long que leur
/// rythme veut donc dire que l'appareil a dormi entre les deux.
///
/// Le seuil est large : un onglet de navigateur en arrière-plan voit ses
/// minuteries ralenties jusqu'à une par minute, et ce n'est pas un sommeil.
class SleepDetector {
  SleepDetector({DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// Un écart plus long entre deux relevés est un appareil qui a dormi. Le
  /// serveur a déjà fermé la séance au bout d'une minute de silence.
  static const sleptAfter = Duration(minutes: 2);

  final DateTime Function() _now;
  DateTime? _last;

  /// L'écart entre les deux derniers relevés : la durée de la veille quand
  /// [slept] vient de la reconnaître.
  Duration get lastGap => _lastGap;
  Duration _lastGap = Duration.zero;

  /// Relève l'heure, et dit si l'appareil a dormi depuis le relevé précédent.
  /// Le premier relevé ne fait que poser le repère.
  bool slept() {
    final now = _now();
    final last = _last;
    _last = now;
    _lastGap = last == null ? Duration.zero : now.difference(last);
    return _lastGap > sleptAfter;
  }
}
