import 'package:dio/dio.dart';

/// Porte la session du téléphone à l'appareil dont il vient de lire le QR.
///
/// L'envoi n'était tenté qu'une fois. Or le premier échoue souvent sans que
/// rien ne soit cassé : sur un iPhone, il est refusé tant que la demande
/// d'accès au réseau local est à l'écran, et une télé au Wi-Fi endormi peut
/// manquer la première connexion. Il fallait alors tout rescanner.
///
/// On fait donc le tour des adresses jusqu'à ce que l'une réponde, pendant
/// [window]. Seul le silence fait passer à la suite : une réponse, même un
/// refus, vient de l'appareil qui a affiché le code.
class TvLinkDelivery {
  TvLinkDelivery({
    required this.endpoints,
    required this.post,
    required this.alive,
    this.window = const Duration(seconds: 15),
    this.pause = const Duration(milliseconds: 1500),
    Future<void> Function(Duration)? wait,
    Duration Function()? elapsed,
  })  : _wait = wait ?? Future<void>.delayed,
        _elapsed = elapsed ?? _stopwatch();

  /// Où livrer, dans l'ordre à essayer.
  final List<Uri> endpoints;

  /// Un envoi. Rend le code HTTP, lève [DioException] sans réponse.
  final Future<int?> Function(Uri endpoint) post;

  /// Faux quand l'écran est parti : on n'envoie plus une session.
  final bool Function() alive;

  /// Au-delà, aucun nouveau tour ne commence.
  final Duration window;
  final Duration pause;
  final Future<void> Function(Duration) _wait;
  final Duration Function() _elapsed;

  static Duration Function() _stopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// Vrai si l'appareil a accepté, faux s'il a refusé. Relance la dernière
  /// erreur quand personne n'a répondu.
  Future<bool> run() async {
    // Un envoi parti sans réponse a pu arriver : l'appareil dit alors 409 au
    // suivant, et il est bel et bien connecté.
    var mayHaveArrived = false;
    while (true) {
      late DioException last;
      for (final endpoint in endpoints) {
        if (!alive()) return false;
        try {
          final status = await post(endpoint);
          return status == 200 || (status == 409 && mayHaveArrived);
        } on DioException catch (error) {
          last = error;
          mayHaveArrived |= error.type != DioExceptionType.connectionTimeout &&
              error.type != DioExceptionType.connectionError;
        }
      }
      if (_elapsed() >= window) throw last;
      await _wait(pause);
    }
  }
}
