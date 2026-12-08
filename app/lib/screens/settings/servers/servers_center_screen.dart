import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../pages/servers_page.dart';

/// Le centre des serveurs ouvert seul, depuis « Gérer les serveurs » du menu
/// du compte : la même page que Paramètres › Serveurs, avec sa barre.
class ServersCenterScreen extends StatelessWidget {
  const ServersCenterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(tr('Serveurs'))),
      body: const ServersPage(),
    );
  }
}
