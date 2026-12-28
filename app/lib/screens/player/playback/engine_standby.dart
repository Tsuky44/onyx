import 'playback_session.dart';

/// Ce qu'un moteur peut avancer du média suivant pendant que le précédent se
/// termine, sans gêner celui-ci.
///
/// Les moteurs n'ont pas la même marge : mpv, sur un ordinateur, tient un
/// second fichier ouvert en pause ([session]) ; ExoPlayer et AetherEngine ne
/// gardent que des octets, parce qu'un téléviseur n'a souvent qu'un décodeur
/// 4K. Tous sont bornés à quelques secondes de film.
abstract interface class EngineStandby {
  /// Le moteur déjà ouvert sur le média, ou null s'il n'y en a pas : la
  /// lecture construit alors le sien, comme d'habitude.
  PlaybackSession? get session;

  /// Avance [url] depuis son début, sans rien jouer.
  Future<void> open(String url, {required List<String> audioPriorities});

  /// La lecture reprend [session] : ses tampons retrouvent leur taille.
  Future<void> promote();

  /// Personne n'en veut : tout est rendu.
  Future<void> discard();
}
