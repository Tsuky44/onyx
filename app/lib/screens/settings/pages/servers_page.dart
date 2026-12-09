import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../servers/servers_center.dart';
import '../widgets/settings_ui.dart';

/// Paramètres › Serveurs : le centre des serveurs ([ServersCenter]).
///
/// La carte « Serveur actif » et son adresse vivaient à part, à côté de la
/// liste : l'adresse se change maintenant dans la fiche de chaque serveur,
/// actif ou non. Sur un écran large, toutes les fiches sont côte à côte.
class ServersPage extends StatelessWidget {
  const ServersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: tr('Serveurs'),
      description: tr('Les serveurs Onyx de cet appareil, leur état, et la '
          'progression que vos comptes partagent d’un serveur à l’autre.'),
      // Pleine largeur dans les paramètres ; seule, sous sa barre (menu du
      // compte), la page garde sa colonne bornée.
      maxWidth: SettingsPage.cardsMaxWidth,
      fill: true,
      inlineDescription: true,
      children: const [ServersCenter()],
    );
  }
}
