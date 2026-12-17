import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Le binding de l'app, sans arbre d'accessibilité en debug sous Windows.
///
/// Dès qu'un logiciel du poste interroge UI Automation, Flutter recalcule tout
/// l'arbre sémantique à chaque image — et l'accueil en dessine en continu (le
/// carrousel). En debug ce calcul prend 6 ms sur 6,6 ms d'image, sur le thread
/// qui traite aussi la souris : les clics attendent. Sans lui, 0,7 ms.
///
/// Pour travailler sur l'accessibilité :
/// `flutter run -d windows --dart-define=ONYX_SEMANTICS=true`.
void ensureAppBinding() {
  const semantics = bool.fromEnvironment('ONYX_SEMANTICS');
  if (kDebugMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.windows &&
      !semantics) {
    _NoSemanticsBinding();
  } else {
    WidgetsFlutterBinding.ensureInitialized();
  }
}

class _NoSemanticsBinding extends WidgetsFlutterBinding {
  @override
  bool get semanticsEnabled => false;
}
