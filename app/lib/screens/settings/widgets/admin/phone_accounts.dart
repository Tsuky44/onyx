import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../providers/auth_provider.dart';
import '../../../../services/api_client.dart';
import '../../settings_sections.dart';
import '../admin_prompts.dart';
import '../settings_category_body.dart';
import '../settings_labeled_group.dart';
import '../settings_ui.dart';
import '../user_rights.dart';
import 'account_rights_pages.dart';
import 'user_account_page.dart';

/// Les comptes sur un téléphone, rangés par rôle : toucher une ligne ouvre la
/// fiche du compte ([UserAccountPage]).
///
/// Remplace la liste dont chaque ligne portait un menu de trois points, posé
/// sous le nom faute de place, à une hauteur différente d'une ligne à l'autre
/// (ADR 2027-01-02-fytroz-une-fiche-par-compte-sur-telephone).
class PhoneAccounts extends StatefulWidget {
  const PhoneAccounts({super.key});

  @override
  State<PhoneAccounts> createState() => _PhoneAccountsState();
}

class _PhoneAccountsState extends State<PhoneAccounts> {
  List<User>? _users;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _countRequests();
  }

  Future<void> _load() async {
    try {
      final users = await context.read<ApiClient>().getUsers();
      if (!mounted) return;
      setState(() {
        _users = users;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = adminErrorText(e));
      // Les droits ont pu être retirés pendant que l'écran était ouvert.
      context.read<AuthProvider>().refreshProfile();
    }
  }

  /// La pastille de l'onglet Accès, avant même qu'on l'ouvre.
  Future<void> _countRequests() async {
    try {
      final requests = await context.read<ApiClient>().getAccessRequests();
      if (!mounted) return;
      SettingsSectionCount(SettingsSections.access, requests.length)
          .dispatch(context);
    } catch (_) {
      // Sans pastille : l'onglet Accès dira lui-même ce qui ne va pas.
    }
  }

  Future<void> _open(User user) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => UserAccountPage(user: user),
    ));
    // La fiche a pu changer ses droits, ou supprimer le compte.
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) return SettingsBanner(error, tone: BannerTone.error);
    final users = _users;
    if (users == null) {
      return const SettingsLabeledGroup(children: [SettingsLoading()]);
    }

    final me = context.watch<AuthProvider>().currentUser;
    final meId = me?.id;
    final admins = <User>[];
    final members = <User>[];
    final children = <User>[];
    for (final user in users) {
      if (user.isOwner) {
        admins.insert(0, user);
      } else if (user.isChild) {
        children.add(user);
      } else if (user.permissions.isAdmin) {
        admins.add(user);
      } else {
        members.add(user);
      }
    }

    Widget group(String label, List<User> accounts) => SettingsLabeledGroup(
          label: label,
          dividerIndent: 70,
          children: [
            for (final user in accounts)
              SettingsTile(
                leading: UserAvatar(user.username, size: 40, rounded: true),
                title: user.username,
                subtitle: accountShortSummary(user, isMe: user.id == meId),
                onTap: () => _open(user),
              ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (admins.isNotEmpty)
          group(tr('Administrateurs · {0}', [admins.length]), admins),
        if (members.isNotEmpty)
          group(tr('Membres · {0}', [members.length]), members),
        if (children.isNotEmpty)
          group(tr('Enfants · {0}', [children.length]), children),
        AccountRightsLinks(users: users, viewer: me, onChanged: _load),
      ],
    );
  }
}
