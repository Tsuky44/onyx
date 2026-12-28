import '../../models/media_subtitle_track.dart';
import 'cast_receiver.dart';

/// Ce que lit le téléviseur, à la place de ce que lit le téléphone (ADR-0014 :
/// les capacités déclarées sont celles de qui décode).
///
/// Les noms des paramètres sont ceux que `ParseCapabilities` lit côté serveur
/// (`server/streaming/capabilities.go`), comme
/// `PlaybackCapabilities.toQueryParameters`.
abstract final class CastProfile {
  /// Le récepteur média par défaut de Google lit le HLS en MPEG-TS, H.264
  /// 8 bits et AAC. Un Chromecast « Google TV » décode davantage, mais rien ne
  /// le dit au téléphone avant la lecture : on vise ce que tous lisent, en
  /// stéréo et sans HDR, au barreau 1080p.
  ///
  /// Une Apple TV lit le HLS d'Apple en fMP4 : HEVC, HDR, son multicanal, et
  /// le Dolby Digital tel quel. `remux=1` : le serveur recopie l'image quand
  /// elle s'y prête, au lieu de la réencoder (comme pour l'AVPlayer du
  /// téléphone, ADR-0035). Le Dolby Vision reste au téléphone : la session ne
  /// le publie pas d'une façon qu'une sortie AirPlay sache reprendre.
  ///
  /// [compatible] : ce que lisent tous les écrans AirPlay, H.264 en SDR et
  /// stéréo. Un téléviseur qui refuse le HEVC ou le HDR ne le dit pas : il
  /// reste sur du noir, et c'est la diffusion qui le constate.
  static Map<String, String> capabilities(CastKind kind,
          {bool compatible = false}) =>
      switch (kind) {
        CastKind.airplay when compatible => const {
            'container': 'fmp4',
            'vcodec': 'h264',
            'acodec': 'aac',
            'channels': '2',
            'bitdepth': '8',
            'hdr': '0',
            'dv': '0',
            'remux': '1',
          },
        CastKind.chromecast => const {
            'container': 'ts',
            'vcodec': 'h264',
            'acodec': 'aac',
            'channels': '2',
            'bitdepth': '8',
            'hdr': '0',
            'dv': '0',
            'progressive': '1',
          },
        CastKind.airplay => const {
            'container': 'fmp4',
            'vcodec': 'hevc,h264',
            'acodec': 'aac,ac3,eac3',
            'channels': '6',
            'bitdepth': '10',
            'hdr': '1',
            'dv': '0',
            'h264bitdepth': '8',
            'remux': '1',
            'encode': 'hevc',
          },
      };

  /// Le barreau demandé : 1080p pour un Chromecast, 4K pour une Apple TV (le
  /// serveur descend de lui-même sous la résolution du fichier).
  static String quality(CastKind kind, {bool compatible = false}) =>
      switch (kind) {
        CastKind.chromecast => '1080p',
        CastKind.airplay => compatible ? '1080p' : '2160p',
      };

  /// Les sous-titres que l'on peut proposer. Une Apple TV n'a que les
  /// sous-titres image, incrustés par le serveur : la session HLS ne publie pas
  /// de piste texte qu'AirPlay sache choisir, et le serveur n'incruste jamais
  /// le texte.
  static List<MediaSubtitleTrack> subtitles(
          CastKind kind, List<MediaSubtitleTrack> tracks) =>
      kind == CastKind.airplay
          ? tracks.where((track) => track.image).toList()
          : tracks;

  /// Segments fMP4 : le récepteur a besoin de le savoir pour une playlist HLS.
  static bool fmp4(CastKind kind) => kind == CastKind.airplay;
}
