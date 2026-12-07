import 'package:flutter/foundation.dart';

/// La demande de revenir à l'accueil, faite par un lecteur laissé en pause
/// qui s'est fermé seul (`PlayerDozeGuard`).
///
/// Un signal global parce que le lecteur est une route du navigateur racine,
/// pas un enfant de la coquille qui tient les onglets (`MainShell`).
abstract final class HomeReturn {
  static final ValueNotifier<int> _requests = ValueNotifier<int>(0);

  /// Prévient à chaque demande.
  static Listenable get requests => _requests;

  static void request() => _requests.value++;
}
