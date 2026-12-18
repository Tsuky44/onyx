/// Le front montant du drapeau « première image peinte » d'un moteur natif.
///
/// ExoPlayer et AetherEngine republient un état complet à chaque événement et
/// à chaque relevé de position ; le drapeau y reste vrai tant que le média
/// est ouvert, et retombe à l'ouverture suivante. Seul son passage de faux à
/// vrai dit qu'une image vient d'arriver : c'est lui que
/// [PlaybackSession.firstFrames] publie. Un état du média précédent encore en
/// route (vrai après vrai) ne passe donc jamais pour une nouvelle image.
class FirstFrameEdge {
  bool _last = false;

  /// Vrai quand [shown] vient de passer à vrai.
  bool rises(bool shown) {
    final rose = shown && !_last;
    _last = shown;
    return rose;
  }
}
