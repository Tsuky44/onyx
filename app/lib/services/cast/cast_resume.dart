import '../../utils/app_platform.dart';
import '../api_client.dart';
import 'cast_playback.dart';
import 'google_cast_backend.dart';

/// Reprend la télécommande d'un Chromecast qui lit encore, après que l'app a
/// été fermée pendant la diffusion.
///
/// Sur Android seulement : ouvrir le contexte Cast sur iPhone lance la
/// recherche sur le réseau local, donc la demande d'autorisation du système,
/// et une fiche de film n'est pas l'endroit où la voir surgir. Sur iPhone, le
/// contexte ne s'ouvre qu'à la feuille « Diffuser sur… ». Une lecture AirPlay,
/// elle, s'arrête avec l'app : il n'y a rien à reprendre.
abstract final class CastResume {
  static bool _tried = false;

  /// Une seule tentative par lancement de l'app : le SDK ne restaure une
  /// session qu'à l'ouverture de son contexte.
  static Future<void> tryOnce(ApiClient api) async {
    if (_tried || !AppPlatform.isAndroid) return;
    _tried = true;
    if (!await GoogleCastBackend.ensureReady()) return;
    // Le SDK restaure la session juste après l'ouverture du contexte, sans
    // dire quand il a fini : on lui laisse le temps d'une poignée de main.
    await Future<void>.delayed(const Duration(seconds: 3));
    final resumed = GoogleCastBackend.resume();
    if (resumed == null || CastPlayback.current.value != null) return;
    final (receiver, data) = resumed;
    if (CastPlayback.adopt(api: api, receiver: receiver, data: data) == null) {
      // Il lit autre chose qu'un média d'Onyx : on ne s'y accroche pas, et
      // on ne l'arrête pas non plus.
      await receiver.detach();
    }
  }
}
