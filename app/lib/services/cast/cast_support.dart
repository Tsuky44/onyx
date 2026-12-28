import '../../models/device_video.dart';
import '../../tv/tv_mode.dart';
import '../../utils/app_platform.dart';

/// Où la diffusion vers un téléviseur sans Onyx a un sens.
///
/// Un téléphone ou une tablette, Android ou iPhone : le SDK Google Cast n'a
/// que ces deux plateformes, et AirPlay vidéo que l'iPhone. Un téléviseur
/// reçoit, il n'envoie pas (comme « Lire sur un autre appareil »), et une vidéo
/// de l'appareil n'est pas sur le serveur, où le téléviseur irait la chercher.
abstract final class CastSupport {
  static bool get onThisDevice =>
      (AppPlatform.isAndroid || AppPlatform.isIOS) && !TvMode.isTv;

  /// AirPlay vidéo : l'iPhone et l'iPad seulement.
  static bool get airPlay => AppPlatform.isIOS && !TvMode.isTv;

  static bool canCast(int mediaId) => onThisDevice && !isDeviceVideoId(mediaId);
}
