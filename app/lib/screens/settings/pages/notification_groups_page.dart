import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_icons.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../notifications/notice_group_cards.dart';
import '../notifications/notice_kinds.dart';
import '../notifications/notice_level_picker.dart';
import '../notifications/notice_settings_model.dart';
import '../notifications/notice_settings_states.dart';
import '../widgets/settings_ui.dart';

/// « Groupes » : l'administration règle les notifications de plusieurs
/// personnes d'un coup (ADR 2026-12-25-fytroz-notifications-par-groupes).
class NotificationGroupsPage extends StatefulWidget {
  const NotificationGroupsPage({super.key});

  @override
  State<NotificationGroupsPage> createState() => _NotificationGroupsPageState();
}

class _NotificationGroupsPageState extends State<NotificationGroupsPage> {
  late final GroupNoticeSettings _model =
      GroupNoticeSettings(context.read<ApiClient>())..load();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _create() => _model.create(tr('Nouveau groupe'));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _model,
        builder: (context, _) => NoticePageBody(model: _model, page: _page),
      );

  Widget _page(BuildContext context, Widget kinds) {
    final group = _model.group;
    return SettingsPage(
      title: tr('Groupes de notifications'),
      description: tr('Réglez une fois pour plusieurs personnes. Chaque '
          'compte appartient à un seul groupe.'),
      fill: true,
      inlineDescription: true,
      maxWidth: SettingsPage.cardsMaxWidth,
      onRefresh: _model.load,
      actions: [
        if (group != null)
          TvFocusable(
            focusScale: 1,
            enabled: !_model.busy,
            onSelect: _create,
            child: FilledButton.icon(
              onPressed: _model.busy ? null : _create,
              icon: const Icon(AppIcons.add, size: 16),
              label: Text(tr('Nouveau groupe')),
            ),
          ),
      ],
      children: [
        if (!_model.supported)
          const NoticeSettingsUnsupported()
        else if (group == null)
          _model.error == null
              ? const SettingsLoading()
              : NoticeSettingsFailure(
                  error: _model.error!, onRetry: _model.load)
        else ...[
          NoticeGroupTabs(model: _model),
          NoticeGroupName(
              key: ValueKey('name-${group.id}'), model: _model, group: group),
          SettingsCardRow(
            children: [
              NoticeGroupMembers(
                  key: ValueKey('members-${group.id}'),
                  model: _model,
                  group: group),
              NoticeGroupRules(model: _model, group: group),
            ],
          ),
          NoticeLevelPicker(model: _model),
          kinds,
        ],
      ],
    );
  }
}
