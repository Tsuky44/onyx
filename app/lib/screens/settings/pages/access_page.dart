import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../access_requests_section.dart';
import '../user_admin_sections.dart';
import '../widgets/settings_ui.dart';

/// Qui entre sur le serveur : les demandes d'accès et les invitations, dans un
/// onglet à elles sur un téléphone. Un ordinateur les montre sous la liste des
/// comptes.
class AccessPage extends StatefulWidget {
  const AccessPage({super.key});

  @override
  State<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends State<AccessPage> {
  /// Chaque section charge la sienne : tirer la page vers le bas les remonte à
  /// neuf plutôt que de leur faire partager un chargement.
  int _generation = 0;

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: tr('Accès'),
      description: tr(
          'Les personnes qui demandent un accès et vos liens d’invitation.'),
      onRefresh: () async => setState(() => _generation++),
      children: [
        AccessRequestsSection(key: ValueKey('requests-$_generation')),
        InvitationsSection(key: ValueKey('invitations-$_generation')),
      ],
    );
  }
}
