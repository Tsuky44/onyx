/// Le point de reprise au moment de lancer la lecture, sans faire attendre
/// l'image derrière un serveur lent.
///
/// Le contrôleur a déjà ouvert le flux à [openedAt] : la seconde que l'accueil
/// connaissait, après avoir laissé au serveur un court délai pour la
/// confirmer. L'écran attendait ensuite la réponse du serveur, sans borne,
/// avant d'appeler `play` : un serveur qui interroge Emby pouvait tenir
/// plusieurs secondes une image déjà prête, en pause sous son cache.
///
/// Flux ouvert à un point connu : la réponse déjà arrivée l'emporte, sinon on
/// part de [openedAt] et [resumeNeedsLateCorrection] rattrape l'écart.
/// Flux ouvert sans point connu ([openedAt] négatif) : la réponse reste
/// attendue, parce que partir du début puis sauter ferait entendre les
/// premières secondes du film.
Future<int> settledResumePoint(Future<int> server, {required int openedAt}) {
  if (openedAt < 0) return server;
  return server.timeout(Duration.zero, onTimeout: () => openedAt);
}

/// Ce que l'ouverture laisse au serveur pour donner le point de reprise, et où
/// elle se fait s'il n'a pas répondu à temps.
///
/// [known] : le point que l'appareil connaît déjà (la rangée de l'accueil, une
/// reprise demandée, un épisode enchaîné), 0 pour un média pas commencé ; null
/// quand l'appareil n'en sait rien. Un point connu n'attend qu'une
/// confirmation brève : la réponse tardive est rattrapée par
/// [resumeNeedsLateCorrection]. Un 0 connu passait jusqu'ici pour un point
/// inconnu, et un film jamais commencé attendait le serveur 1,5 s.
///
/// [fallbackSeconds] négatif : ouverture au début, `startPlayback` sautera au
/// point du serveur quand il répondra.
({Duration wait, int fallbackSeconds}) resumeOpenPlan(int? known) {
  if (known == null) {
    return (wait: const Duration(milliseconds: 1500), fallbackSeconds: -1);
  }
  return (
    wait: const Duration(milliseconds: 400),
    fallbackSeconds: known >= 3 ? known : 0,
  );
}

/// À combien de secondes du point de départ la réponse du serveur vaut un
/// saut. La même tolérance que l'ouverture : en dessous, on ne refait pas un
/// démarrage pour quelques secondes.
const resumeToleranceSeconds = 5;

/// Jusqu'où la lecture peut avoir avancé depuis son départ pour qu'une
/// réponse tardive la déplace encore. Au-delà, ou en arrière du départ,
/// quelqu'un a déjà choisi sa place.
const _lateCorrectionWindowSeconds = 30;

/// Si la réponse du serveur, arrivée après le départ, doit déplacer la
/// lecture.
///
/// [startedAt] est la seconde d'où la lecture est partie, [serverSeconds] ce
/// que le serveur a fini par répondre, [positionSeconds] où en est la lecture.
bool resumeNeedsLateCorrection({
  required int startedAt,
  required int serverSeconds,
  required int positionSeconds,
}) {
  if ((serverSeconds - startedAt).abs() <= resumeToleranceSeconds) return false;
  final progressed = positionSeconds - startedAt;
  return progressed >= 0 && progressed <= _lateCorrectionWindowSeconds;
}
