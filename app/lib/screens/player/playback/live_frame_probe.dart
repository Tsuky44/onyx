import 'playback_session.dart';

/// Les images rendues à l'instant, pour [FrozenClock] : seulement quand le
/// moteur les compte en direct, et seulement quand l'écran est vu.
///
/// Trois façons de se tromper, écartées ici plutôt que chez l'appelant :
/// - mpv rend sous `renderedFrames` le nombre d'images du fichier, qui ne
///   bouge jamais : seul un moteur qui dit [PlaybackDiagnostics.liveFrameCount]
///   est lu, et un moteur qui ne le dit pas n'est plus interrogé (un relevé
///   complet de mpv chaque seconde coûterait pour rien) ;
/// - en arrière-plan, Android reprend la surface : plus rien à peindre, le
///   compte s'arrête alors que la lecture est saine ;
/// - un compte à zéro est un rendu vidéo pas encore lancé (ou un média sans
///   piste vidéo) : rien à juger.
class LiveFrameProbe {
  LiveFrameProbe({required this.session, required this.visible});

  /// La session en cours : elle change avec la qualité Auto (ADR-0056).
  final PlaybackSession Function() session;

  /// L'écran du lecteur est vu.
  final bool Function() visible;

  PlaybackSession? _withoutLiveCount;

  Future<int?> read() async {
    final current = session();
    if (identical(current, _withoutLiveCount) || !visible()) return null;
    final info = await current.readDiagnostics();
    if (!info.liveFrameCount) {
      _withoutLiveCount = current;
      return null;
    }
    final frames = info.renderedFrames;
    return frames != null && frames > 0 ? frames : null;
  }
}
