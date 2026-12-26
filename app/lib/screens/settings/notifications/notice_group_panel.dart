import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../services/notices/notice_kind_look.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../widgets/global/notices/notice_style.dart';
import '../widgets/settings_ui.dart';
import 'notice_group_parts.dart';
import 'notice_settings_model.dart';

enum _Tab { notifications, accounts }

/// Le groupe choisi : son nom, puis ses notifications ou ses comptes.
class NoticeGroupPanel extends StatefulWidget {
  const NoticeGroupPanel({
    super.key,
    required this.model,
    required this.group,
    required this.shown,
    required this.onShow,
    this.onTest,
  });

  final GroupNoticeSettings model;
  final NoticeGroup group;

  /// La sorte de l'aperçu. Sa famille est celle qui est ouverte.
  final NoticeKind shown;
  final ValueChanged<NoticeKind> onShow;

  /// Là où l'aperçu n'a pas la place d'être : l'essai se lance d'ici.
  final VoidCallback? onTest;

  @override
  State<NoticeGroupPanel> createState() => _NoticeGroupPanelState();
}

class _NoticeGroupPanelState extends State<NoticeGroupPanel> {
  _Tab _tab = _Tab.notifications;

  @override
  void didUpdateWidget(NoticeGroupPanel old) {
    super.didUpdateWidget(old);
    // Un groupe neuf s'ouvre sur ce qu'il y a à choisir.
    if (old.group.id != widget.group.id && widget.model.naming) {
      _tab = _Tab.notifications;
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final group = widget.group;
    final count = model.countOf(group);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(model: model, group: group, onTest: widget.onTest),
        const SizedBox(height: 10),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
            ),
          ),
          child: Wrap(
            spacing: 26,
            children: [
              _TabButton(
                label: tr('Notifications'),
                count: count,
                selected: _tab == _Tab.notifications,
                onTap: () => setState(() => _tab = _Tab.notifications),
              ),
              _TabButton(
                label: tr('Comptes'),
                count: group.members.length,
                selected: _tab == _Tab.accounts,
                onTap: () => setState(() => _tab = _Tab.accounts),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        switch (_tab) {
          _Tab.notifications => _Kinds(
              model: model,
              group: group,
              shown: widget.shown,
              onShow: widget.onShow),
          _Tab.accounts => _Accounts(model: model, group: group),
        },
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.model,
    required this.group,
    required this.onTest,
  });

  final GroupNoticeSettings model;
  final NoticeGroup group;
  final VoidCallback? onTest;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (model.naming)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: NoticeGroupNameField(
                      key: ValueKey('name-${group.id}'),
                      model: model,
                      group: group,
                      autofocus: true,
                    ),
                  )
                else
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          noticeGroupName(group.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: AppType.choiceTitle,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      TvFocusable(
                        focusScale: 1,
                        borderRadius: BorderRadius.circular(999),
                        onSelect: model.startNaming,
                        child: IconButton(
                          tooltip: tr('Renommer'),
                          onPressed: model.startNaming,
                          icon: const Icon(AppIcons.edit,
                              size: 18, color: AppColors.textSecondary),
                        ),
                      ),
                    ],
                  ),
                Text(
                  [
                    accountCount(group.members.length),
                    noticeCount(model.countOf(group)),
                    if (group.isDefault) tr('groupe par défaut'),
                  ].join(', '),
                  style: noticeHint,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (onTest != null) ...[
            TvFocusable(
              focusScale: 1,
              onSelect: onTest,
              child: FilledButton.icon(
                onPressed: onTest,
                icon: const Icon(AppIcons.bell, size: 18),
                label: Text(tr('Tester')),
              ),
            ),
            const SizedBox(width: 4),
          ],
          NoticeGroupMenu(model: model, group: group),
        ],
      );
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: TvFocusable(
          focusScale: 1,
          borderRadius: BorderRadius.circular(8),
          onSelect: onTap,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: AnimatedContainer(
              duration: AppMotion.fade(context, AppMotion.micro),
              constraints: const BoxConstraints(minHeight: 46),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 2,
                    color:
                        selected ? AppColors.textPrimary : Colors.transparent,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: selected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                      fontSize: AppType.callout,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('$count', style: noticeHint),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Les familles en tuiles, et les cases de celle qui est ouverte.
class _Kinds extends StatelessWidget {
  const _Kinds({
    required this.model,
    required this.group,
    required this.shown,
    required this.onShow,
  });

  final GroupNoticeSettings model;
  final NoticeGroup group;
  final NoticeKind shown;
  final ValueChanged<NoticeKind> onShow;

  @override
  Widget build(BuildContext context) {
    final families = noticeFamilies(model.kinds);
    final open = families
        .where((family) => family.$1.id == shown.category)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Tiles(
          children: [
            for (final (category, kinds) in families)
              _FamilyTile(
                category: category,
                on: kinds.where(group.has).length,
                of: kinds.length,
                selected: category.id == shown.category,
                onTap: () => onShow(kinds.first),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (open case (final category, final kinds))
          _FamilyCard(
            category: category,
            kinds: kinds,
            model: model,
            group: group,
            shown: shown,
            onShow: onShow,
          ),
        if (group.nameServer != null)
          SettingsGroup(
              children: [NoticeServerNameTile(model: model, group: group)]),
      ],
    );
  }
}

/// Des tuiles qui remplissent chaque rangée, la dernière comprise : sept
/// familles en deux rangées ne laissent pas de trou.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.children});

  final List<Widget> children;

  static const double _gap = 8;
  static const double _minWidth = 112;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final columns = ((constraints.maxWidth + _gap) / (_minWidth + _gap))
            .floor()
            .clamp(2, 4);
        return Column(
          children: [
            for (var i = 0; i < children.length; i += columns)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : _gap),
                child: Row(
                  children: [
                    for (final (index, tile)
                        in children.skip(i).take(columns).indexed) ...[
                      if (index > 0) const SizedBox(width: _gap),
                      Expanded(child: tile),
                    ],
                  ],
                ),
              ),
          ],
        );
      });
}

class _FamilyTile extends StatelessWidget {
  const _FamilyTile({
    required this.category,
    required this.on,
    required this.of,
    required this.selected,
    required this.onTap,
  });

  final NoticeCategoryLook category;
  final int on;
  final int of;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    final ink = on > 0 ? AppColors.textPrimary : AppColors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: '${category.label}, ${tr('{0} sur {1}', [on, of])}',
      excludeSemantics: true,
      onTap: onTap,
      child: TvFocusable(
        focusScale: 1,
        borderRadius: radius,
        onSelect: onTap,
        child: Material(
          color: selected ? AppColors.surfaceHover : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              width: 1.5,
              color: selected ? AppColors.textPrimary : Colors.transparent,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: SizedBox(
              height: 104,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(category.icon, size: 20, color: ink),
                        const Spacer(),
                        Text(
                          '$on/$of',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppType.footnote,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          category.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink,
                            fontSize: AppType.subhead,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: on / of,
                        minHeight: 3,
                        color: AppColors.textPrimary,
                        backgroundColor: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FamilyCard extends StatelessWidget {
  const _FamilyCard({
    required this.category,
    required this.kinds,
    required this.model,
    required this.group,
    required this.shown,
    required this.onShow,
  });

  final NoticeCategoryLook category;
  final List<NoticeKind> kinds;
  final GroupNoticeSettings model;
  final NoticeGroup group;
  final NoticeKind shown;
  final ValueChanged<NoticeKind> onShow;

  @override
  Widget build(BuildContext context) {
    final all = kinds.every(group.has);
    void flipAll() => model.choose(group, kinds, !all);
    return SettingsCard(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 0, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category.label,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: AppType.headline,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(noticeFamilyLimit(category.id) ?? category.hint,
                          style: noticeHint),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                TvFocusable(
                  focusScale: 1,
                  onSelect: flipAll,
                  child: TextButton(
                    onPressed: flipAll,
                    child: Text(all ? tr('Tout décocher') : tr('Tout cocher')),
                  ),
                ),
              ],
            ),
          ),
          for (final kind in kinds)
            _KindRow(
              kind: kind,
              on: group.has(kind),
              selected: kind.kind == shown.kind,
              onShow: () => onShow(kind),
              onToggle: () {
                onShow(kind);
                model.choose(group, [kind], !group.has(kind));
              },
            ),
        ],
      ),
    );
  }
}

class _KindRow extends StatelessWidget {
  const _KindRow({
    required this.kind,
    required this.on,
    required this.selected,
    required this.onShow,
    required this.onToggle,
  });

  final NoticeKind kind;
  final bool on;
  final bool selected;
  final VoidCallback onShow;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final look = noticeKindLook(kind.kind);
    return NoticeChoiceRow(
      selected: selected,
      onShow: onShow,
      onToggle: onToggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 3, 4, 3),
        child: Row(
          children: [
            Icon(look.icon, size: 20, color: NoticeStyle.colorOf(look.tone)),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                kind.label,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            NoticeCheck(value: on, label: kind.label, onTap: onToggle),
          ],
        ),
      ),
    );
  }
}

/// Qui est dans le groupe, qui n'y est pas, et où vont les nouveaux.
class _Accounts extends StatelessWidget {
  const _Accounts({required this.model, required this.group});

  final GroupNoticeSettings model;
  final NoticeGroup group;

  @override
  Widget build(BuildContext context) {
    final people = model.data!.people;
    final inside = [
      for (final person in people)
        if (group.members.contains(person.id)) person,
    ];
    final outside = [
      for (final person in people)
        if (!group.members.contains(person.id)) person,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: tr('Dans ce groupe'),
          dividerIndent: 64,
          // On en sort en allant dans un autre.
          footer: group.isDefault && outside.isEmpty && inside.length > 1
              ? tr('Pour en sortir un compte, ajoutez-le à un autre groupe.')
              : null,
          children: [
            if (inside.isEmpty)
              SettingsEmptyNote(tr('Personne dans ce groupe pour l’instant.')),
            for (final person in inside)
              NoticePersonRow(
                person: person,
                action: group.isDefault ? null : tr('Retirer'),
                onTap: () => model.remove(person),
              ),
          ],
        ),
        if (outside.isNotEmpty)
          SettingsGroup(
            title: tr('Autres comptes'),
            dividerIndent: 64,
            children: [
              for (final person in outside)
                NoticePersonRow(
                  person: person,
                  detail: tr('Dans {0}',
                      [noticeGroupName(model.groupOf(person)?.name ?? '')]),
                  action: tr('Ajouter'),
                  strong: true,
                  onTap: () => model.add(group, person),
                ),
            ],
          ),
        SettingsGroup(
            children: [NoticeDefaultTile(model: model, group: group)]),
      ],
    );
  }
}
