import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import 'notice_group_parts.dart';
import 'notice_settings_model.dart';

/// Les groupes du serveur, à gauche : on choisit celui qu'on règle à côté.
class NoticeGroupRail extends StatelessWidget {
  const NoticeGroupRail({super.key, required this.model});

  final GroupNoticeSettings model;

  @override
  Widget build(BuildContext context) {
    void create() => model.create();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 14, bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('Groupes'),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TvFocusable(
                focusScale: 1,
                enabled: !model.busy,
                borderRadius: BorderRadius.circular(999),
                onSelect: create,
                child: IconButton(
                  style: noticeSoftButton,
                  tooltip: tr('Nouveau groupe'),
                  onPressed: model.busy ? null : create,
                  icon: const Icon(AppIcons.add, size: 18),
                ),
              ),
            ],
          ),
        ),
        for (final group in model.data!.groups)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _GroupTab(
              group: group,
              count: model.countOf(group),
              selected: group.id == model.group?.id,
              onTap: () => model.select(group),
            ),
          ),
      ],
    );
  }
}

class _GroupTab extends StatelessWidget {
  const _GroupTab({
    required this.group,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final NoticeGroup group;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.surfaceHover : Colors.transparent,
        borderRadius: radius,
        child: TvFocusable(
          focusScale: 1,
          borderRadius: radius,
          onSelect: onTap,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                            fontSize: AppType.callout,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          group.isDefault
                              ? tr('{0}, par défaut', [noticeCount(count)])
                              : noticeCount(count),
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
          ),
        ),
      ),
    );
  }
}
