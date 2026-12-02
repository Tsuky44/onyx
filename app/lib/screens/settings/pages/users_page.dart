import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../providers/auth_provider.dart';
import '../../../tv/tv_mode.dart';
import '../access_requests_section.dart';
import '../user_admin_sections.dart';
import '../widgets/admin/users_master_detail.dart';
import '../widgets/settings_ui.dart';
import '../../../l10n/tr.dart';

class UsersPage extends StatelessWidget {
  const UsersPage({super.key});

  /// Sous cette largeur de page, la liste, la fiche et les demandes n'ont plus
  /// la place d'être côte à côte : la page reprend la liste d'un téléphone.
  static const double _masterDetailFrom = 1000;

  @override
  Widget build(BuildContext context) {
    final perms = context.watch<AuthProvider>().permissions;
    final isWide = SettingsLayout.maybeOf(context)?.isWide ?? false;

    return SettingsPage(
      fill: true,
      title: tr('Utilisateurs'),
      description: perms.manageUsers
          ? tr('Les comptes du serveur et leurs droits, les personnes qui '
              'demandent un accès et les liens d’invitation.')
          : tr(
              'Les personnes qui demandent un accès et vos liens d’invitation.'),
      children: [
        LayoutBuilder(builder: (context, constraints) {
          // Un inviteur sans manage_users voit aussi ces sections — et
          // seulement ses propres liens.
          const side = [AccessRequestsSection(), InvitationsSection()];
          final masterDetail = perms.manageUsers &&
              isWide &&
              !TvScope.of(context) &&
              constraints.maxWidth >= _masterDetailFrom;
          if (masterDetail) return const UsersMasterDetail(side: side);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (perms.manageUsers) const UsersSection(),
              ...side,
            ],
          );
        }),
      ],
    );
  }
}
