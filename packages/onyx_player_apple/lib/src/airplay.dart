import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// La diffusion AirPlay de l'iPhone (`AirPlayCast.swift`).
///
/// Un AVPlayer à part, qui ne dessine pas sur le téléphone : il lit l'URL
/// donnée (une session HLS du serveur, ticket dans l'URL) et la passe à
/// l'Apple TV que l'on a choisie avec [AirPlayRouteButton]. Ce paquet ne sait
/// rien des médias : c'est l'app qui ouvre la session et rapporte la
/// progression.
class OnyxAirPlay {
  OnyxAirPlay._();

  static const MethodChannel _methods =
      MethodChannel('onyx_player_apple/airplay');
  static const EventChannel _events =
      EventChannel('onyx_player_apple/airplay/events');

  static Stream<AirPlayStatus>? _statuses;

  /// L'état de la sortie et du lecteur, à chaque changement et chaque
  /// seconde pendant une lecture.
  static Stream<AirPlayStatus> get statuses =>
      _statuses ??= _events.receiveBroadcastStream().map((event) =>
          AirPlayStatus.fromMap(Map<Object?, Object?>.from(event as Map)));

  /// Le nom de l'écran AirPlay où part le son, ou null.
  static Future<String?> routeName() =>
      _methods.invokeMethod<String>('routeName');

  /// Ouvre la liste des écrans AirPlay du système, par le dernier
  /// [AirPlayRouteButton] affiché. Faux quand iOS ne s'y prête pas : le bouton
  /// reste à toucher.
  static Future<bool> showPicker() async =>
      await _methods.invokeMethod<bool>('showPicker') ?? false;

  /// Charge [url] d'avance, en pause, pendant que l'on choisit l'écran :
  /// [load] avec la même adresse part alors aussitôt. [stop] y renonce.
  static Future<void> prepare(String url) =>
      _methods.invokeMethod('prepare', {'url': url});

  /// Lit [url] à partir de [startSeconds] (dans la session, pas dans le
  /// fichier).
  static Future<void> load(String url, {double startSeconds = 0}) =>
      _methods.invokeMethod('load', {'url': url, 'start': startSeconds});

  static Future<void> play() => _methods.invokeMethod('play');

  static Future<void> pause() => _methods.invokeMethod('pause');

  static Future<void> seek(double seconds) =>
      _methods.invokeMethod('seek', {'seconds': seconds});

  /// [index] dans [AirPlayStatus.audio].
  static Future<void> selectAudio(int index) =>
      _methods.invokeMethod('selectAudio', {'index': index});

  /// [index] dans [AirPlayStatus.subtitles], ou null pour aucun.
  static Future<void> selectSubtitle(int? index) =>
      _methods.invokeMethod('selectSubtitle', {'index': index ?? -1});

  static Future<void> stop() => _methods.invokeMethod('stop');
}

/// Ce que dit `AirPlayCast.swift` de la sortie et du lecteur.
@immutable
class AirPlayStatus {
  const AirPlayStatus({
    this.route,
    this.routesAvailable = false,
    this.picking = false,
    this.external = false,
    this.state,
    this.position = 0,
    this.duration = 0,
    this.audio = const [],
    this.subtitles = const [],
    this.error,
  });

  /// L'écran AirPlay choisi, ou null quand le son reste sur le téléphone.
  final String? route;

  /// Un écran AirPlay est à portée.
  final bool routesAvailable;

  /// La liste des écrans AirPlay du système est ouverte.
  final bool picking;

  /// L'image passe sur l'écran AirPlay.
  final bool external;

  /// `loading`, `buffering`, `playing`, `paused`, `ended`, `failed`, ou null
  /// sans lecteur.
  final String? state;

  /// En secondes, depuis le début de la session.
  final double position;
  final double duration;

  /// Les pistes de la session, dans l'ordre où `selectAudio` et
  /// `selectSubtitle` les comptent.
  final List<String> audio;
  final List<String> subtitles;
  final String? error;

  factory AirPlayStatus.fromMap(Map<Object?, Object?> map) {
    List<String> names(Object? value) =>
        value is List ? value.map((e) => '$e').toList() : const [];
    double seconds(Object? value) =>
        value is num && value.isFinite ? value.toDouble() : 0;
    return AirPlayStatus(
      route: map['route'] as String?,
      routesAvailable: map['routesAvailable'] == true,
      picking: map['picking'] == true,
      external: map['external'] == true,
      state: map['state'] as String?,
      position: seconds(map['position']),
      duration: seconds(map['duration']),
      audio: names(map['audio']),
      subtitles: names(map['subtitles']),
      error: map['error'] as String?,
    );
  }
}

/// Le bouton AirPlay du système (`AVRoutePickerView`). Rien hors de l'iPhone.
class AirPlayRouteButton extends StatelessWidget {
  const AirPlayRouteButton({super.key, this.size = 44});

  /// Doit correspondre à `AirPlayPickerFactory.viewType` côté Swift.
  static const String _viewType = 'onyx_player_apple/airplay_picker';

  final double size;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }
    return SizedBox.square(
      dimension: size,
      child: const UiKitView(viewType: _viewType),
    );
  }
}
