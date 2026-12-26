import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../services/notices/notice_kind_look.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/notices/notice_style.dart';
import '../widgets/settings_ui.dart';
import 'notice_group_parts.dart';
import 'notice_settings_model.dart';
import 'notice_trial.dart';

/// Les groupes sur un téléphone : une carte par groupe, qu'on ouvre.
class NoticeGroupList extends StatelessWidget {
  const NoticeGroupList({super.key, required this.model});

  final GroupNoticeSettings model;

  static const int _facesShown = 5;

  Future<void> _create(BuildContext context) async {
    await model.create();
    // Refusé par le serveur, rien n'est à nommer : on reste sur la liste.
    if (model.naming && context.mounted) await _open(context);
  }

  Future<void> _open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => NoticeGroupScreen(model: model)));

  @override
  Widget build(BuildContext context) {
    final names = {
      for (final person in model.data!.people) person.id: person.username,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in model.data!.groups)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  model.select(group);
                  _open(context);
                },
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              noticeGroupName(group.name),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: AppType.headline,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (group.isDefault) ...[
                            const SizedBox(width: 8),
                            SettingsPill(tr('Par défaut'),
                                color: AppColors.success),
                          ],
                          const SizedBox(width: 8),
                          const Icon(AppIcons.chevronRight,
                              size: 18, color: AppColors.textSecondary),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          for (final id in group.members.take(_facesShown))
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: UserAvatar(names[id] ?? '', size: 28),
                            ),
                          if (group.members.length > _facesShown)
                            Text('+${group.members.length - _facesShown}',
                                style: noticeHint),
                          if (group.members.isEmpty)
                            Text(accountCount(0), style: noticeHint),
                          Expanded(
                            child: Text(
                              noticeCount(model.countOf(group)),
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: noticeHint,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            onPressed: model.busy ? null : () => _create(context),
            icon: const Icon(AppIcons.add, size: 18),
            label: Text(tr('Nouveau groupe')),
          ),
        ),
      ],
    );
  }
}

/// Un groupe sur un téléphone, avec le bouton d'essai qui flotte dessus.
class NoticeGroupScreen extends StatefulWidget {
  const NoticeGroupScreen({super.key, required this.model});

  final GroupNoticeSettings model;

  @override
  State<NoticeGroupScreen> createState() => _NoticeGroupScreenState();
}

class _NoticeGroupScreenState extends State<NoticeGroupScreen> {
  final Set<String> _open = {};
  NoticeKind? _shown;
  bool _adding = false;

  GroupNoticeSettings get _model => widget.model;

  @override
  void initState() {
    super.initState();
    final first = noticeFamilies(_model.kinds).firstOrNull;
    if (first != null) _open.add(first.$1.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _model,
        builder: (context, _) {
          final group = _model.group;
          final kinds = _model.kinds;
          if (group == null || kinds.isEmpty) {
            return Scaffold(
              backgroundColor: AppColors.background,
              appBar: AppBar(),
              body: const SettingsLoading(),
            );
          }
          final shown = kinds
                  .where((kind) => kind.kind == _shown?.kind)
                  .firstOrNull ??
              defaultNoticeKind(kinds);
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              title: Text(noticeGroupName(group.name)),
              actions: [
                NoticeGroupMenu(
                  model: _model,
                  group: group,
                  onDeleted: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 8),
              ],
            ),
            body: Stack(
              children: [
                ListView(
                  // La place du bouton qui flotte, pour que la dernière ligne
                  // se lise et se coche.
                  padding: EdgeInsets.fromLTRB(
                      16, 12, 16, 120 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    _group(group),
                    _summary(group, kinds),
                    for (final (category, kinds) in noticeFamilies(kinds))
                      _Family(
                        category: category,
                        kinds: kinds,
                        model: _model,
                        group: group,
                        open: _open.contains(category.id),
                        shown: shown,
                        onOpen: () => setState(() {
                          if (!_open.remove(category.id)) {
                            _open.add(category.id);
                          }
                        }),
                        onShow: (kind) => setState(() => _shown = kind),
                      ),
                  ],
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _TestButton(kind: shown),
                ),
              ],
            ),
          );
        },
      );

  Widget _group(NoticeGroup group) {
    final people = _model.data!.people;
    final outside = [
      for (final person in people)
        if (!group.members.contains(person.id)) person,
    ];
    return SettingsCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoticeGroupNameField(
            key: ValueKey('name-${group.id}'),
            model: _model,
            group: group,
            autofocus: _model.naming,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final person in people)
                if (group.members.contains(person.id))
                  _Member(
                    name: person.username,
                    // Du groupe par défaut, on sort en entrant dans un autre.
                    onRemove: group.isDefault
                        ? null
                        : () => _model.remove(person),
                  ),
              if (outside.isNotEmpty)
                FilledButton(
                  style: noticeSoftButton,
                  onPressed: () => setState(() => _adding = !_adding),
                  child: Text(
                      _adding ? tr('Fermer') : tr('Ajouter un compte')),
                )
              else if (group.members.isEmpty)
                Text(tr('Personne dans ce groupe pour l’instant.'),
                    style: noticeHint),
            ],
          ),
          if (_adding)
            for (final person in outside)
              NoticePersonRow(
                person: person,
                detail: tr('Dans {0}',
                    [noticeGroupName(_model.groupOf(person)?.name ?? '')]),
                action: tr('Ajouter'),
                strong: true,
                onTap: () => _model.add(group, person),
              ),
          const SizedBox(height: 6),
          NoticeDefaultTile(model: _model, group: group),
          NoticeServerNameTile(model: _model, group: group),
        ],
      ),
    );
  }

  Widget _summary(NoticeGroup group, List<NoticeKind> kinds) {
    final count = _model.countOf(group);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 0, 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr('{0} sur {1}', [count, kinds.length]),
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: AppType.callout,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          FilledButton(
            style: noticeSoftButton,
            onPressed: count == kinds.length
                ? null
                : () => _model.choose(group, kinds, true),
            child: Text(tr('Tout')),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: noticeSoftButton,
            onPressed:
                count == 0 ? null : () => _model.choose(group, kinds, false),
            child: Text(tr('Rien')),
          ),
        ],
      ),
    );
  }
}

/// Un compte du groupe, et de quoi l'en sortir.
class _Member extends StatelessWidget {
  const _Member({required this.name, required this.onRemove});

  final String name;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: EdgeInsets.only(left: 6, right: onRemove == null ? 14 : 0),
        decoration: BoxDecoration(
          color: AppColors.surfaceHover,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            UserAvatar(name, size: 32),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: tr('Retirer {0} du groupe', [name]),
                onPressed: onRemove,
                icon: const Icon(AppIcons.close,
                    size: 16, color: AppColors.textSecondary),
              ),
          ],
        ),
      );
}

class _Family extends StatelessWidget {
  const _Family({
    required this.category,
    required this.kinds,
    required this.model,
    required this.group,
    required this.open,
    required this.shown,
    required this.onOpen,
    required this.onShow,
  });

  final NoticeCategoryLook category;
  final List<NoticeKind> kinds;
  final GroupNoticeSettings model;
  final NoticeGroup group;
  final bool open;
  final NoticeKind shown;
  final VoidCallback onOpen;
  final ValueChanged<NoticeKind> onShow;

  @override
  Widget build(BuildContext context) {
    final count = kinds.where(group.has).length;
    final all = count == kinds.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 0, 8),
              child: Row(
                children: [
                  NoticeCheck(
                    value: all ? true : (count == 0 ? false : null),
                    label: tr('{0}, tout', [category.label]),
                    onTap: () => model.choose(group, kinds, !all),
                  ),
                  Expanded(
                    child: Semantics(
                      expanded: open,
                      button: true,
                      child: InkWell(
                        onTap: onOpen,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 11, 14, 11),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  category.label,
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: AppType.callout,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(tr('{0} sur {1}', [count, kinds.length]),
                                  style: noticeHint),
                              const SizedBox(width: 10),
                              AnimatedRotation(
                                turns: open ? 0.5 : 0,
                                duration: AppMotion.move(
                                    context, AppMotion.micro),
                                child: const Icon(AppIcons.expand,
                                    size: 18,
                                    color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (noticeFamilyLimit(category.id) case final limit?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                        child: Text(limit, style: noticeHint),
                      ),
                    for (final kind in kinds) _row(kind),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(NoticeKind kind) {
    final look = noticeKindLook(kind.kind);
    final on = group.has(kind);
    void toggle() {
      onShow(kind);
      model.choose(group, [kind], !on);
    }

    return NoticeChoiceRow(
      selected: kind.kind == shown.kind,
      onShow: () => onShow(kind),
      onToggle: toggle,
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 4, right: 10),
        child: Row(
          children: [
            NoticeCheck(value: on, label: kind.label, onTap: toggle),
            const SizedBox(width: 4),
            Container(
              width: 32,
              height: 32,
              decoration: const BoxDecoration(
                  color: AppColors.surfaceHover, shape: BoxShape.circle),
              child: Icon(look.icon,
                  size: 17, color: NoticeStyle.colorOf(look.tone)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    kind.label,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (kind.sample.body.isNotEmpty)
                    Text(
                      kind.sample.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// « Tester », en bas au centre, au-dessus des lignes qui s'effacent dessous.
class _TestButton extends StatelessWidget {
  const _TestButton({required this.kind});

  final NoticeKind kind;

  @override
  Widget build(BuildContext context) => Stack(
        alignment: Alignment.bottomCenter,
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x000A0A0A), AppColors.background],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
              child: Semantics(
                button: true,
                label: tr('Tester « {0} »', [kind.label]),
                excludeSemantics: true,
                onTap: () => showNoticeTest(context, kind),
                child: Material(
                  color: AppColors.textPrimary,
                  elevation: 8,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => showNoticeTest(context, kind),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 9, 24, 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(AppIcons.bell,
                              size: 20, color: AppColors.background),
                          const SizedBox(width: 14),
                          Flexible(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('Tester'),
                                  style: const TextStyle(
                                    color: AppColors.background,
                                    fontSize: AppType.body,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  kind.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF48484A),
                                    fontSize: AppType.footnote,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
}
