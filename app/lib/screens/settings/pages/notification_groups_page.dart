import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../services/api_client.dart';
import '../notifications/notice_group_panel.dart';
import '../notifications/notice_group_parts.dart';
import '../notifications/notice_group_phone.dart';
import '../notifications/notice_group_rail.dart';
import '../notifications/notice_preview.dart';
import '../notifications/notice_settings_model.dart';
import '../notifications/notice_settings_states.dart';
import '../notifications/notice_trial.dart';
import '../widgets/settings_ui.dart';

/// « Notifications », dans l'administration : des groupes, les notifications
/// de chacun et ses comptes (ADR
/// 2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes).
class NotificationGroupsPage extends StatefulWidget {
  const NotificationGroupsPage({super.key});

  /// En dessous, les groupes et celui qu'on règle ne tiennent plus côte à
  /// côte : la liste, puis un écran par groupe.
  static const double sideBySide = 620;

  /// À partir de là, l'aperçu tient à droite.
  static const double withPreview = 960;

  @override
  State<NotificationGroupsPage> createState() => _NotificationGroupsPageState();
}

class _NotificationGroupsPageState extends State<NotificationGroupsPage> {
  late final GroupNoticeSettings _model =
      GroupNoticeSettings(context.read<ApiClient>())..load();
  String? _shown;

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _model,
        builder: (context, _) => SettingsPage(
          title: tr('Notifications'),
          description: tr('Un groupe dit ce que reçoivent ses comptes. Chaque '
              'compte est dans un seul groupe.'),
          fill: true,
          maxWidth: SettingsPage.cardsMaxWidth,
          onRefresh: _model.load,
          children: [
            if (!_model.supported)
              const NoticeSettingsUnsupported()
            else if (_model.group case final group?
                when _model.kinds.isNotEmpty)
              LayoutBuilder(
                builder: (context, constraints) =>
                    _groups(group, constraints.maxWidth),
              )
            else if (_model.error case final error?)
              NoticeSettingsFailure(error: error, onRetry: _model.load)
            else
              const SettingsLoading(),
          ],
        ),
      );

  Widget _groups(NoticeGroup group, double width) {
    if (width < NotificationGroupsPage.sideBySide) {
      return NoticeGroupList(model: _model);
    }
    final kinds = _model.kinds;
    final shown = kinds.where((kind) => kind.kind == _shown).firstOrNull ??
        defaultNoticeKind(kinds);
    final preview = width >= NotificationGroupsPage.withPreview;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: preview ? 208 : 184,
          child: NoticeGroupRail(model: _model),
        ),
        const SizedBox(width: 24),
        Expanded(
          child: NoticeGroupPanel(
            model: _model,
            group: group,
            shown: shown,
            onShow: (kind) => setState(() => _shown = kind.kind),
            onTest: preview ? null : () => testNotice(context, shown),
          ),
        ),
        if (preview) ...[
          const SizedBox(width: 24),
          SizedBox(width: 340, child: NoticePreview(kind: shown)),
        ],
      ],
    );
  }
}
