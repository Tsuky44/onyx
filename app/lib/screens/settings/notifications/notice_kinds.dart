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
import 'notice_preview.dart';
import 'notice_settings_model.dart';

/// Les familles qui ont au moins une sorte pour ce compte.
List<(NoticeCategoryLook, List<NoticeKind>)> _families(NoticeKindsModel model) =>
    [
      for (final category in noticeCategories())
        (
          category,
          [
            for (final kind in model.kinds)
              if (kind.category == category.id) kind,
          ],
        ),
    ].where((family) => family.$2.isNotEmpty).toList();

/// « 9 sur 12 » : les sortes qui préviennent ailleurs que dans la cloche.
String _count(NoticeKindsModel model, List<NoticeKind> kinds) {
  final on = kinds.where((kind) {
    final channels = model.channelsOf(kind);
    return channels.phone || channels.desktop;
  }).length;
  return tr('{0} sur {1}', [on, kinds.length]);
}

/// Les familles en accordéon, sur un écran large : chaque sorte a ses trois
/// boutons, et la toucher la montre dans l'aperçu.
class NoticeKindsAccordion extends StatefulWidget {
  const NoticeKindsAccordion({
    super.key,
    required this.model,
    required this.selected,
    required this.onSelect,
  });

  final NoticeKindsModel model;
  final String? selected;
  final ValueChanged<NoticeKind> onSelect;

  @override
  State<NoticeKindsAccordion> createState() => _NoticeKindsAccordionState();
}

class _NoticeKindsAccordionState extends State<NoticeKindsAccordion> {
  /// La première famille s'ouvre d'elle-même : fermée, la page ne montrerait
  /// pas qu'il y a des boutons dedans.
  late String? _open = _families(widget.model).firstOrNull?.$1.id;

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _KindsHeader(model: model),
        for (final (category, kinds) in _families(model))
          SettingsCard(
            padding: const EdgeInsets.all(6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CategoryRow(
                  category: category,
                  count: _count(model, kinds),
                  open: _open == category.id,
                  onTap: () => setState(() =>
                      _open = _open == category.id ? null : category.id),
                ),
                AnimatedSize(
                  duration: AppMotion.move(context, AppMotion.emphasis),
                  curve: AppMotion.curve,
                  alignment: Alignment.topCenter,
                  child: _open != category.id
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          children: [
                            const SizedBox(height: 4),
                            for (final kind in kinds)
                              _KindRow(
                                model: model,
                                kind: kind,
                                selected: widget.selected == kind.kind,
                                onTap: () => widget.onSelect(kind),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Les familles sur un téléphone : une liste, puis une page par famille, puis
/// une page par sorte avec son aperçu.
class NoticeKindsList extends StatelessWidget {
  const NoticeKindsList({super.key, required this.model});

  final NoticeKindsModel model;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _KindsHeader(model: model, channels: false),
          SettingsCard(
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                for (final (category, kinds) in _families(model))
                  _CategoryRow(
                    category: category,
                    count: _count(model, kinds),
                    onTap: () => _openCategory(context, category),
                  ),
              ],
            ),
          ),
        ],
      );

  void _openCategory(BuildContext context, NoticeCategoryLook category) {
    pushSettingsSubpage(
      context,
      title: category.label,
      builder: (_) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => SettingsPage(
          title: category.label,
          description: category.hint,
          children: [
            SettingsCard(
              padding: const EdgeInsets.all(6),
              child: Column(
                children: [
                  for (final kind in model.kinds)
                    if (kind.category == category.id)
                      _KindRow(
                        model: model,
                        kind: kind,
                        selected: false,
                        opens: true,
                        onTap: () => _openKind(context, kind),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openKind(BuildContext context, NoticeKind kind) {
    pushSettingsSubpage(
      context,
      title: kind.label,
      builder: (_) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final channels = model.channelsOf(kind);
          void set(NoticeChannels next) => model.setChannels(kind, next);
          return SettingsPage(
            title: kind.label,
            description: kind.sample.body,
            children: [
              SettingsGroup(
                children: [
                  for (final channel in _Channel.values)
                    SettingsSwitchTile(
                      icon: channel.icon,
                      title: channel.label,
                      value: channel.of(channels),
                      onChanged: model.canEdit
                          ? (value) => set(channel.set(channels, value))
                          : null,
                    ),
                ],
              ),
              NoticePreview(model: model, kind: kind),
            ],
          );
        },
      ),
    );
  }
}

class _KindsHeader extends StatelessWidget {
  const _KindsHeader({required this.model, this.channels = true});

  final NoticeKindsModel model;

  /// Nommer les trois colonnes de boutons.
  final bool channels;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 14, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                model.kindsTitle,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.headline,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (channels)
              Text(
                tr('Téléphone, ordinateur, cloche'),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.footnote,
                ),
              ),
          ],
        ),
      );
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.count,
    required this.onTap,
    this.open,
  });

  final NoticeCategoryLook category;
  final String count;
  final VoidCallback onTap;

  /// Null : la ligne mène à une page au lieu de se déplier.
  final bool? open;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);
    final open = this.open;
    return Semantics(
      button: true,
      expanded: open,
      child: TvFocusable(
        focusScale: 1,
        borderRadius: radius,
        onSelect: onTap,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(category.icon,
                      size: 18, color: AppColors.textPrimary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _TwoLines(title: category.label, body: category.hint),
                ),
                const SizedBox(width: 10),
                Text(
                  count,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedRotation(
                  duration: AppMotion.move(context),
                  turns: open == null ? 0 : (open ? 0.75 : 0.25),
                  child: const Icon(AppIcons.chevronRight,
                      size: 16, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TwoLines extends StatelessWidget {
  const _TwoLines({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.body,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            body,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.footnote,
            ),
          ),
        ],
      );
}

enum _Channel {
  phone,
  desktop,
  bell;

  IconData get icon => switch (this) {
        _Channel.phone => AppIcons.phone,
        _Channel.desktop => AppIcons.laptop,
        _Channel.bell => AppIcons.bell,
      };

  String get label => switch (this) {
        _Channel.phone => tr('Téléphone'),
        _Channel.desktop => tr('Ordinateur'),
        _Channel.bell => tr('Cloche'),
      };

  bool of(NoticeChannels channels) => switch (this) {
        _Channel.phone => channels.phone,
        _Channel.desktop => channels.desktop,
        _Channel.bell => channels.bell,
      };

  NoticeChannels set(NoticeChannels channels, bool value) => switch (this) {
        _Channel.phone => channels.copyWith(phone: value),
        _Channel.desktop => channels.copyWith(desktop: value),
        _Channel.bell => channels.copyWith(bell: value),
      };
}

/// Une sorte : son icône, son exemple, et ses trois boutons.
class _KindRow extends StatelessWidget {
  const _KindRow({
    required this.model,
    required this.kind,
    required this.selected,
    required this.onTap,
    this.opens = false,
  });

  final NoticeKindsModel model;
  final NoticeKind kind;
  final bool selected;

  /// Toucher la ligne ouvre la page de la sorte, avec son aperçu.
  final bool opens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = noticeKindLook(kind.kind);
    final channels = model.channelsOf(kind);
    final radius = BorderRadius.circular(12);
    return LayoutBuilder(builder: (context, constraints) {
      // Sur un téléphone, les boutons passent sous le texte plutôt que de ne
      // lui laisser que trois lettres.
      final narrow = constraints.maxWidth < 440;
      final toggles = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final channel in _Channel.values) ...[
            if (channel != _Channel.phone) const SizedBox(width: 6),
            _ChannelButton(
              channel: channel,
              kind: kind.label,
              on: channel.of(channels),
              onTap: model.canEdit
                  ? () => model.setChannels(
                      kind, channel.set(channels, !channel.of(channels)))
                  : null,
            ),
          ],
        ],
      );
      final text = Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              shape: BoxShape.circle,
            ),
            child: Icon(look.icon,
                size: 16, color: NoticeStyle.colorOf(look.tone)),
          ),
          const SizedBox(width: 12),
          Expanded(child: _TwoLines(title: kind.label, body: kind.sample.body)),
          if (opens) ...[
            const SizedBox(width: 8),
            const Icon(AppIcons.chevronRight,
                size: 18, color: AppColors.textSecondary),
          ],
        ],
      );
      return Material(
        color: selected
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.transparent,
        borderRadius: radius,
        child: TvFocusable(
          focusScale: 1,
          borderRadius: radius,
          onSelect: onTap,
          childFocus: true,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: narrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        text,
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.only(left: 46),
                          child: toggles,
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: text),
                        const SizedBox(width: 12),
                        toggles,
                      ],
                    ),
            ),
          ),
        ),
      );
    });
  }
}

class _ChannelButton extends StatelessWidget {
  const _ChannelButton({
    required this.channel,
    required this.kind,
    required this.on,
    required this.onTap,
  });

  final _Channel channel;
  final String kind;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);
    return Tooltip(
      message: channel.label,
      excludeFromSemantics: true,
      child: Semantics(
        toggled: on,
        label: '$kind, ${channel.label}',
        excludeSemantics: true,
        onTap: onTap,
        child: TvFocusable(
          focusScale: 1,
          enabled: onTap != null,
          borderRadius: radius,
          onSelect: onTap,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: AnimatedContainer(
              duration: AppMotion.fade(context, AppMotion.micro),
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.transparent,
                borderRadius: radius,
                border: Border.all(
                  color: on
                      ? Colors.transparent
                      : Colors.white.withValues(alpha: 0.12),
                ),
              ),
              child: Icon(
                channel.icon,
                size: 18,
                color: on ? AppColors.textPrimary : AppColors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La page d'une ou deux colonnes : les réglages, et l'aperçu qui reste en vue
/// à droite quand l'écran est assez large.
class NoticePageBody extends StatefulWidget {
  const NoticePageBody({
    super.key,
    required this.model,
    required this.page,
  });

  final NoticeKindsModel model;

  /// La page, avec la liste des sortes à y poser.
  final Widget Function(BuildContext context, Widget kinds) page;

  static const double _previewWidth = 396;
  static const double _sideBySide = 940;

  @override
  State<NoticePageBody> createState() => _NoticePageBodyState();
}

class _NoticePageBodyState extends State<NoticePageBody> {
  String? _selected;

  NoticeKind? get _shown {
    final kinds = widget.model.kinds;
    return kinds.where((kind) => kind.kind == _selected).firstOrNull ??
        // La plus parlante d'abord : une affiche, un parcours complet.
        kinds.where((kind) => kind.kind == 'request_ready').firstOrNull ??
        kinds.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = SettingsLayout.maybeOf(context)?.isWide ?? false;
      if (!wide || constraints.maxWidth < NoticePageBody._sideBySide) {
        return widget.page(context, NoticeKindsList(model: widget.model));
      }
      final shown = _shown;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: widget.page(
              context,
              NoticeKindsAccordion(
                model: widget.model,
                selected: shown?.kind,
                onSelect: (kind) => setState(() => _selected = kind.kind),
              ),
            ),
          ),
          if (shown != null)
            SizedBox(
              width: NoticePageBody._previewWidth,
              // À la hauteur des cartes, sous la ligne du titre.
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(0, 66, 20, 32),
                child: NoticePreview(model: widget.model, kind: shown),
              ),
            ),
        ],
      );
    });
  }
}
