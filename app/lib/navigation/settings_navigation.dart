import 'package:material_ui/material_ui.dart';

import '../screens/settings/settings_screen.dart';
import '../tv/tv_mode.dart';
import '../utils/responsive.dart';
import 'shell_navigator.dart';

/// Ouvre les paramètres, à la page [section] si elle est dite.
///
/// Sur un écran de bureau, ils s'ouvrent sous la barre d'Onyx, comme une
/// fiche : on ne quitte pas l'app pour les régler, et un onglet de la barre
/// ramène où l'on était. Un téléphone les ouvre en plein écran ; un téléviseur
/// n'a pas de navigateur sous sa barre.
void openSettings(BuildContext context, {String? section}) {
  final underBar = AppLayout.isWide(context) && !TvScope.of(context);
  final navigator = underBar
      ? shellNavigatorOf(context)
      : Navigator.of(context, rootNavigator: true);
  navigator.push(
    MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(initialSection: section)),
  );
}
