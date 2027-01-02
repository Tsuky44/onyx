import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../settings_labeled_group.dart';
import '../settings_switch_theme.dart';
import '../settings_ui.dart';
import '../user_rights.dart';
import 'account_rights_support.dart';
import 'arrival_rights_editor.dart';
import 'bulk_rights_draft.dart';
import 'bulk_rights_editor.dart';

/// Le profil par défaut et les droits de plusieurs comptes, là où la liste n'a
/// pas de volet à côté d'elle : un téléphone, un téléviseur, une fenêtre
/// étroite. Chacun a sa page.

/// Les deux lignes qui y mènent, sous la liste des comptes. Rien sur un serveur
/// qui ne les connaît pas.
class AccountRightsLinks extends StatelessWidget {
  const AccountRightsLinks({
    super.key,
    required this.users,
    required this.viewer,
    required this.onChanged,
  });

  final List<User> users;
  final User? viewer;

  /// Des droits ont changé : la liste est à relire.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final viewer = this.viewer;
    if (viewer == null) return const SizedBox.shrink();
    final changeable = [
      for (final user in users)
        if (mayChangeWithOthers(user, viewer)) user,
    ];
    return AccountRightsSupport(
      builder: (context, supported) => !supported
          ? const SizedBox.shrink()
          : SettingsLabeledGroup(
              label: tr('Droits'),
              dividerIndent: 64,
              children: [
                SettingsTile(
                  icon: AppIcons.shield,
                  title: tr('Profil par défaut'),
                  subtitle: tr('Les droits d’un nouveau compte'),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => const ArrivalRightsPage())),
                ),
                if (changeable.length > 1)
                  SettingsTile(
                    icon: AppIcons.edit,
                    title: tr('Modifier plusieurs comptes'),
                    subtitle: tr('Donner ou retirer des droits d’un coup'),
                    onTap: () async {
                      final saved = await Navigator.of(context).push(
                          MaterialPageRoute<bool>(
                              builder: (_) => BulkRightsPage(
                                  users: changeable, viewer: viewer)));
                      if (saved == true) onChanged();
                    },
                  ),
              ],
            ),
    );
  }
}

class _RightsPage extends StatelessWidget {
  const _RightsPage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: Text(title)),
        body: Theme(
          data: Theme.of(context)
              .copyWith(switchTheme: SettingsSwitchTheme.standard),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class ArrivalRightsPage extends StatelessWidget {
  const ArrivalRightsPage({super.key});

  @override
  Widget build(BuildContext context) => _RightsPage(
        title: tr('Utilisateurs'),
        children: const [ArrivalRightsEditor()],
      );
}

/// Choisir des comptes, puis leurs droits. Rend vrai une fois enregistré.
class BulkRightsPage extends StatefulWidget {
  const BulkRightsPage({super.key, required this.users, required this.viewer});

  /// Les comptes qu'on peut changer ensemble ([mayChangeWithOthers]).
  final List<User> users;
  final User viewer;

  @override
  State<BulkRightsPage> createState() => _BulkRightsPageState();
}

class _BulkRightsPageState extends State<BulkRightsPage> {
  Set<int> _picked = const {};

  @override
  Widget build(BuildContext context) {
    final all = _picked.length == widget.users.length;
    return _RightsPage(
      title: tr('Modifier plusieurs comptes'),
      children: [
        SettingsLabeledGroup(
          label: tr('Comptes'),
          dividerIndent: 70,
          children: [
            SettingsTile(
              title: all ? tr('Tout désélectionner') : tr('Tout sélectionner'),
              showChevron: false,
              onTap: () => setState(() => _picked =
                  all ? const {} : {for (final user in widget.users) user.id}),
            ),
            for (final user in widget.users)
              MergeSemantics(
                child: Semantics(
                  checked: _picked.contains(user.id),
                  child: SettingsTile(
                    leading: UserAvatar(user.username, size: 40, rounded: true),
                    title: user.username,
                    subtitle: accountShortSummary(user, isMe: false),
                    compactTrailing: true,
                    trailing:
                        AccountPickMark(picked: _picked.contains(user.id)),
                    onTap: () => setState(
                        () => _picked = togglePicked(_picked, user.id)),
                  ),
                ),
              ),
          ],
        ),
        BulkRightsEditor(
          users: [
            for (final user in widget.users)
              if (_picked.contains(user.id)) user,
          ],
          viewer: widget.viewer,
          onSaved: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

Set<int> togglePicked(Set<int> picked, int id) =>
    picked.contains(id) ? ({...picked}..remove(id)) : {...picked, id};

/// Le rond d'un compte qu'on peut choisir. Une icône et non une case : la ligne
/// entière se touche, et le blanc du focus d'un téléviseur effacerait la coche
/// d'une case pleine.
class AccountPickMark extends StatelessWidget {
  const AccountPickMark({super.key, required this.picked});

  final bool picked;

  @override
  Widget build(BuildContext context) => Icon(
        picked ? Icons.check_circle_rounded : Icons.circle_outlined,
        size: 22,
        color: picked ? AppColors.textPrimary : AppColors.textSecondary,
      );
}
