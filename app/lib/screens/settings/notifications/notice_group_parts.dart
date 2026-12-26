import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../models/user.dart' show AccountRef;
import '../../../services/notices/notice_kind_look.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../tv/tv_mode.dart';
import '../../../widgets/global/onyx_menu.dart';
import '../widgets/settings_ui.dart';
import 'notice_settings_model.dart';

/// Les pièces que la page large et celle du téléphone partagent.

const TextStyle noticeHint = TextStyle(
  color: AppColors.textSecondary,
  fontSize: AppType.subhead,
  height: 1.4,
);

/// Le bouton secondaire, gris : le thème peint aussi en blanc un
/// `FilledButton.tonal`, et deux boutons blancs côte à côte se valent.
final ButtonStyle noticeSoftButton = FilledButton.styleFrom(
  backgroundColor: Colors.white.withValues(alpha: 0.1),
  foregroundColor: AppColors.textPrimary,
  disabledBackgroundColor: Colors.white.withValues(alpha: 0.05),
  disabledForegroundColor: AppColors.textMuted,
);

/// Les familles qui ont au moins une sorte ici, avec leurs sortes.
List<(NoticeCategoryLook, List<NoticeKind>)> noticeFamilies(
        List<NoticeKind> kinds) =>
    [
      for (final category in noticeCategories())
        (
          category,
          [
            for (final kind in kinds)
              if (kind.category == category.id) kind,
          ],
        ),
    ].where((family) => family.$2.isNotEmpty).toList();

/// Celle qu'on montre avant tout choix : une demande prête, la plus fournie.
NoticeKind defaultNoticeKind(List<NoticeKind> kinds) =>
    kinds.where((kind) => kind.kind == 'request_ready').firstOrNull ??
    kinds.first;

/// Être dans le groupe ne suffit pas pour toutes les familles.
String? noticeFamilyLimit(String category) => switch (category) {
      'admin' => tr('Seulement pour les comptes qui ont le droit concerné'),
      'family' => tr('Seulement pour les parents d’un profil enfant'),
      _ => null,
    };

String noticeCount(int count) => count == 1
    ? tr('1 notification')
    : tr('{0} notifications', [count]);

String accountCount(int count) => switch (count) {
      0 => tr('Aucun compte'),
      1 => tr('1 compte'),
      _ => tr('{0} comptes', [count]),
    };

/// La case d'une sorte ou d'une famille. [value] nul : une partie seulement.
class NoticeCheck extends StatelessWidget {
  const NoticeCheck({
    super.key,
    required this.value,
    required this.label,
    required this.onTap,
  });

  final bool? value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    final filled = value != false;
    return Semantics(
      checked: value ?? false,
      mixed: value == null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: AnimatedContainer(
              duration: AppMotion.fade(context, AppMotion.micro),
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: filled ? AppColors.textPrimary : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  width: 2,
                  color: filled ? AppColors.textPrimary : AppColors.textMuted,
                ),
              ),
              child: switch (value) {
                true => const Icon(Icons.check_rounded,
                    size: 18, color: AppColors.background),
                null => Container(
                    width: 10, height: 2.5, color: AppColors.background),
                false => null,
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Une ligne que la souris touche en deux endroits (la montrer, la cocher) et
/// que la télécommande prend d'un bloc : s'y poser la montre, OK la coche.
class NoticeChoiceRow extends StatelessWidget {
  const NoticeChoiceRow({
    super.key,
    required this.selected,
    required this.onShow,
    required this.onToggle,
    required this.child,
  });

  final bool selected;
  final VoidCallback onShow;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);
    final tv = TvScope.of(context);
    return Material(
      color:
          selected ? Colors.white.withValues(alpha: 0.08) : Colors.transparent,
      borderRadius: radius,
      child: TvFocusable(
        focusScale: 1,
        borderRadius: radius,
        onSelect: onToggle,
        onFocusChange: (focused) {
          if (focused && tv) onShow();
        },
        child: InkWell(onTap: onShow, borderRadius: radius, child: child),
      ),
    );
  }
}

/// Le nom du groupe, enregistré par OK ou en quittant le champ.
class NoticeGroupNameField extends StatefulWidget {
  const NoticeGroupNameField({
    super.key,
    required this.model,
    required this.group,
    this.autofocus = false,
  });

  final GroupNoticeSettings model;
  final NoticeGroup group;
  final bool autofocus;

  @override
  State<NoticeGroupNameField> createState() => _NoticeGroupNameFieldState();
}

class _NoticeGroupNameFieldState extends State<NoticeGroupNameField> {
  late final TextEditingController _name =
      TextEditingController(text: noticeGroupName(widget.group.name));
  String? _sent;

  @override
  void initState() {
    super.initState();
    // Un groupe neuf s'appelle « Nouveau groupe » : taper remplace ce nom.
    if (widget.autofocus) {
      _name.selection =
          TextSelection(baseOffset: 0, extentOffset: _name.text.length);
    }
  }

  @override
  void didUpdateWidget(NoticeGroupNameField old) {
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
    if (_name.text.trim().isEmpty) {
      _name.text = noticeGroupName(widget.group.name);
    }
    // Entrée enregistre, puis le champ se ferme et perd le focus : une fois
    // suffit.
    if (_name.text == _sent) return;
    _sent = _name.text;
    widget.model.rename(widget.group, _name.text);
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) {
          if (!focused) _save();
        },
        child: TvDeferredKeyboard(
          autofocus: widget.autofocus,
          builder: (context, focusNode, canRequestFocus) => TextField(
            controller: _name,
            focusNode: focusNode,
            canRequestFocus: canRequestFocus,
            maxLength: noticeGroupNameLimit,
            onSubmitted: (_) => _save(),
            // Sur un téléphone, toucher ailleurs ne quitte pas le champ :
            // passer à un autre groupe perdrait le nom qu'on vient d'écrire.
            onTapOutside: (_) => focusNode.unfocus(),
            decoration: InputDecoration(
              labelText: tr('Nom du groupe'),
              counterText: '',
              suffixIcon: ExcludeFocus(
                child: IconButton(
                  tooltip: tr('Enregistrer'),
                  onPressed: focusNode.unfocus,
                  icon: const Icon(AppIcons.check, size: 18),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Les nouveaux comptes entrent dans ce groupe.
class NoticeDefaultTile extends StatelessWidget {
  const NoticeDefaultTile(
      {super.key, required this.model, required this.group});

  final GroupNoticeSettings model;
  final NoticeGroup group;

  @override
  Widget build(BuildContext context) {
    final title = tr('Groupe par défaut');
    final subtitle = tr('Les nouveaux comptes y entrent tout seuls');
    // Il en faut toujours un : on en change en allumant un autre groupe.
    if (group.isDefault) {
      return SettingsTile(
        title: title,
        subtitle: subtitle,
        compactTrailing: true,
        trailing: SettingsPill(tr('Par défaut'), color: AppColors.success),
      );
    }
    return SettingsSwitchTile(
      title: title,
      subtitle: subtitle,
      value: false,
      onChanged: (_) => model.change(group.copyWith(isDefault: true)),
    );
  }
}

/// Dire, ou non, de quel serveur vient chaque notification. Rien sur un serveur
/// qui ne garderait pas le choix.
class NoticeServerNameTile extends StatelessWidget {
  const NoticeServerNameTile(
      {super.key, required this.model, required this.group});

  final GroupNoticeSettings model;
  final NoticeGroup group;

  @override
  Widget build(BuildContext context) {
    final on = group.nameServer;
    if (on == null) return const SizedBox.shrink();
    return SettingsSwitchTile(
      title: tr('Afficher le nom du serveur'),
      subtitle: tr('À la fin du texte, sur un téléphone connecté à plusieurs '
          'serveurs'),
      value: on,
      onChanged: (value) => model.change(group.copyWith(nameServer: value)),
    );
  }
}

/// Demande confirmation, puis supprime le groupe. Rend vrai s'il est supprimé.
Future<bool> deleteNoticeGroup(
    BuildContext context, GroupNoticeSettings model, NoticeGroup group) async {
  final before = model.data?.groups.length ?? 0;
  final confirmed = await confirmSettingsAction(
    context,
    title: tr('Supprimer « {0} » ?', [noticeGroupName(group.name)]),
    message: tr('Ses comptes rejoignent le groupe par défaut et reçoivent ses '
        'notifications.'),
    confirmLabel: tr('Supprimer'),
  );
  if (!confirmed) return false;
  await model.delete(group);
  return (model.data?.groups.length ?? 0) < before;
}

/// « … » : ce qu'on fait rarement d'un groupe.
class NoticeGroupMenu extends StatelessWidget {
  const NoticeGroupMenu({
    super.key,
    required this.model,
    required this.group,
    this.onDeleted,
  });

  final GroupNoticeSettings model;
  final NoticeGroup group;

  /// Le groupe n'existe plus : un écran qui ne montrait que lui se ferme.
  final VoidCallback? onDeleted;

  Future<void> _delete(BuildContext context) async {
    if (await deleteNoticeGroup(context, model, group)) onDeleted?.call();
  }

  @override
  Widget build(BuildContext context) => OnyxMenuButton<VoidCallback>(
        tooltip: tr('Plus d’actions'),
        icon: AppIcons.more,
        iconColor: AppColors.textPrimary,
        enabled: !model.busy,
        items: [
          if (!group.isDefault)
            OnyxMenuItem(
              value: () => model.change(group.copyWith(isDefault: true)),
              icon: AppIcons.people,
              label: tr('En faire le groupe par défaut'),
            ),
          OnyxMenuItem(
            value: () => model.create(from: group),
            icon: AppIcons.copy,
            label: tr('Dupliquer'),
          ),
          if (!group.isDefault)
            OnyxMenuItem(
              value: () => _delete(context),
              icon: AppIcons.delete,
              label: tr('Supprimer'),
              destructive: true,
            ),
        ],
        onSelected: (action) => action(),
      );
}

/// Un compte, dans le groupe ou à y mettre.
class NoticePersonRow extends StatelessWidget {
  const NoticePersonRow({
    super.key,
    required this.person,
    this.detail,
    this.action,
    this.strong = false,
    this.onTap,
  });

  final AccountRef person;
  final String? detail;

  /// Nul : rien à faire pour lui ici.
  final String? action;
  final bool strong;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final detail = this.detail;
    final action = this.action;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            UserAvatar(person.username, size: 38),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    person.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.callout,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (detail != null)
                    Text(detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: noticeHint),
                ],
              ),
            ),
            if (action != null) ...[
              const SizedBox(width: 12),
              Semantics(
                label: '$action, ${person.username}',
                button: true,
                excludeSemantics: true,
                onTap: onTap,
                child: TvFocusable(
                  focusScale: 1,
                  onSelect: onTap,
                  child: FilledButton(
                    onPressed: onTap,
                    style: strong ? null : noticeSoftButton,
                    child: Text(action),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
