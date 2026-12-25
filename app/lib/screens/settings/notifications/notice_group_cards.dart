import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../models/user.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../widgets/settings_ui.dart';
import 'notice_settings_model.dart';

/// Les groupes du serveur, en rangée : on choisit celui qu'on règle dessous.
class NoticeGroupTabs extends StatelessWidget {
  const NoticeGroupTabs({super.key, required this.model});

  final GroupNoticeSettings model;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: SettingsDensity.gapOf(context)),
        child: LayoutBuilder(builder: (context, constraints) {
          final narrow = constraints.maxWidth < 560;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final group in model.data!.groups)
                SizedBox(
                  width: narrow ? constraints.maxWidth : 250,
                  child: _GroupTab(
                    group: group,
                    selected: group.id == model.group?.id,
                    onTap: () => model.select(group),
                  ),
                ),
            ],
          );
        }),
      );
}

class _GroupTab extends StatelessWidget {
  const _GroupTab({
    required this.group,
    required this.selected,
    required this.onTap,
  });

  final NoticeGroup group;
  final bool selected;
  final VoidCallback onTap;

  String get _people => switch (group.members.length) {
        0 => tr('Personne'),
        1 => tr('1 personne'),
        final count => tr('{0} personnes', [count]),
      };

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Semantics(
      button: true,
      selected: selected,
      child: TvFocusable(
        focusScale: 1,
        borderRadius: radius,
        onSelect: onTap,
        child: Material(
          color: selected ? AppColors.surfaceElevated : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
                color: selected ? AppColors.textPrimary : AppColors.border),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          noticeGroupName(group.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: AppType.body,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$_people, ${group.level.label}',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppType.footnote,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (group.isDefault)
                    SettingsPill(tr('Par défaut'), color: AppColors.success),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Le nom du groupe. Enregistré en quittant le champ, pas à chaque lettre.
class NoticeGroupName extends StatefulWidget {
  const NoticeGroupName({super.key, required this.model, required this.group});

  final GroupNoticeSettings model;
  final NoticeGroup group;

  /// La longueur que le serveur accepte.
  static const int maxLength = 40;

  @override
  State<NoticeGroupName> createState() => _NoticeGroupNameState();
}

class _NoticeGroupNameState extends State<NoticeGroupName> {
  late final TextEditingController _name =
      TextEditingController(text: noticeGroupName(widget.group.name));

  @override
  void didUpdateWidget(NoticeGroupName old) {
    super.didUpdateWidget(old);
    if (old.group.name != widget.group.name) {
      _name.text = noticeGroupName(widget.group.name);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    // Le groupe de départ se dit dans la langue de chacun tant que personne
    // ne l'a renommé.
    if (name.isEmpty || name == noticeGroupName(widget.group.name)) {
      _name.text = noticeGroupName(widget.group.name);
      return;
    }
    widget.model.change(widget.group.copyWith(name: name));
  }

  @override
  Widget build(BuildContext context) => SettingsCard(
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) {
            if (!focused) _save();
          },
          child: TvDeferredKeyboard(
            builder: (context, focusNode, canRequestFocus) => TextField(
              controller: _name,
              focusNode: focusNode,
              canRequestFocus: canRequestFocus,
              maxLength: NoticeGroupName.maxLength,
              onSubmitted: (_) => _save(),
              // Sur un téléphone, toucher ailleurs ne quitte pas le champ :
              // passer à un autre groupe perdrait le nom qu'on vient d'écrire.
              onTapOutside: (_) => focusNode.unfocus(),
              decoration: InputDecoration(
                labelText: tr('Nom du groupe'),
                counterText: '',
              ),
            ),
          ),
        ),
      );
}

/// Qui est dans le groupe, et de quoi y mettre quelqu'un.
class NoticeGroupMembers extends StatefulWidget {
  const NoticeGroupMembers(
      {super.key, required this.model, required this.group});

  final GroupNoticeSettings model;
  final NoticeGroup group;

  @override
  State<NoticeGroupMembers> createState() => _NoticeGroupMembersState();
}

class _NoticeGroupMembersState extends State<NoticeGroupMembers> {
  bool _adding = false;

  void _add(AccountRef person) => widget.model.change(widget.group
      .copyWith(members: [...widget.group.members, person.id]));

  /// Personne ne reste sans groupe : on retourne dans celui par défaut.
  void _remove(AccountRef person) {
    final home =
        widget.model.data!.groups.where((g) => g.isDefault).firstOrNull;
    if (home == null) return;
    widget.model.move(person.id, home);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.model.data!;
    final group = widget.group;
    final inside = [
      for (final person in data.people)
        if (group.members.contains(person.id)) person,
    ];
    final outside = [
      for (final person in data.people)
        if (!group.members.contains(person.id)) person,
    ];
    return SettingsGroup(
      title: tr('Membres'),
      trailing: outside.isEmpty
          ? null
          : TvFocusable(
              focusScale: 1,
              onSelect: () => setState(() => _adding = !_adding),
              child: TextButton(
                onPressed: () => setState(() => _adding = !_adding),
                child: Text(_adding ? tr('Fermer') : tr('Ajouter')),
              ),
            ),
      children: [
        if (inside.isEmpty)
          SettingsEmptyNote(tr('Personne dans ce groupe pour l’instant.'))
        else
          Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final person in inside)
                  _MemberChip(
                    person: person,
                    onRemove: group.isDefault ? null : () => _remove(person),
                  ),
              ],
            ),
          ),
        if (_adding)
          for (final person in outside)
            SettingsTile(
              leading: UserAvatar(person.username),
              title: person.username,
              subtitle: tr('Dans {0}', [_groupOf(data, person)]),
              compactTrailing: true,
              trailing: Text(
                tr('Mettre ici'),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () => _add(person),
            ),
      ],
    );
  }

  String _groupOf(NoticeGroups data, AccountRef person) => noticeGroupName(data
          .groups
          .where((group) => group.members.contains(person.id))
          .firstOrNull
          ?.name ??
      '');
}

class _MemberChip extends StatelessWidget {
  const _MemberChip({required this.person, required this.onRemove});

  final AccountRef person;

  /// Null dans le groupe par défaut : on en sort en allant dans un autre.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(999),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 6),
              UserAvatar(person.username, size: 28),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  person.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onRemove == null)
                const SizedBox(width: 14)
              else
                TvFocusable(
                  focusScale: 1,
                  borderRadius: BorderRadius.circular(999),
                  onSelect: onRemove,
                  child: IconButton(
                    tooltip: tr('Retirer {0} du groupe', [person.username]),
                    iconSize: 14,
                    onPressed: onRemove,
                    icon: const Icon(AppIcons.close),
                  ),
                ),
            ],
          ),
        ),
      );
}

/// Où vont les nouveaux comptes, et ce que chacun peut changer pour lui.
class NoticeGroupRules extends StatelessWidget {
  const NoticeGroupRules({super.key, required this.model, required this.group});

  final GroupNoticeSettings model;
  final NoticeGroup group;

  Future<void> _delete(BuildContext context) async {
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Supprimer « {0} » ?', [noticeGroupName(group.name)]),
      message: tr('Ses membres rejoignent le groupe par défaut et prennent '
          'ses réglages.'),
      confirmLabel: tr('Supprimer'),
    );
    if (confirmed) await model.delete(group);
  }

  @override
  Widget build(BuildContext context) => SettingsGroup(
        title: tr('Règles du groupe'),
        children: [
          SettingsTile(
            icon: AppIcons.people,
            title: tr('Groupe par défaut'),
            subtitle: tr('Les nouveaux comptes y entrent tout seuls'),
            showChevron: false,
            compactTrailing: true,
            trailing: group.isDefault
                ? SettingsPill(tr('Par défaut'), color: AppColors.success)
                : Text(
                    tr('Choisir'),
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.subhead,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
            onTap: group.isDefault
                ? null
                : () => model.change(group.copyWith(isDefault: true)),
          ),
          SettingsSwitchTile(
            icon: AppIcons.settings,
            title: tr('Chacun peut ajuster'),
            subtitle: tr('Le groupe donne le départ, la personne garde la '
                'main'),
            value: group.canAdjust,
            onChanged: (value) =>
                model.change(group.copyWith(canAdjust: value)),
          ),
          if (!group.isDefault)
            SettingsTile(
              icon: AppIcons.delete,
              title: tr('Supprimer ce groupe'),
              destructive: true,
              showChevron: false,
              onTap: model.busy ? null : () => _delete(context),
            ),
        ],
      );
}
