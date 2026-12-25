import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../services/api_client.dart';
import '../../../services/new_episodes/new_episode_alerts.dart';
import '../../../services/push/push_notifications.dart';
import '../notifications/notice_delivery_cards.dart';
import '../notifications/notice_kinds.dart';
import '../notifications/notice_level_picker.dart';
import '../notifications/notice_settings_model.dart';
import '../notifications/notice_settings_states.dart';
import '../widgets/new_episode_alerts_group.dart';
import '../widgets/settings_ui.dart';

/// « Notifications » : ce qui prévient ce compte, et où (ADR
/// 2026-12-25-fytroz-notifications-par-groupes). Le serveur garde les
/// réglages ; ils suivent le compte d'un appareil à l'autre.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late final AccountNoticeSettings _model =
      AccountNoticeSettings(context.read<ApiClient>())..load();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _model,
        builder: (context, _) =>
            NoticePageBody(model: _model, page: _page),
      );

  Widget _page(BuildContext context, Widget kinds) {
    final settings = _model.settings;
    return SettingsPage(
      title: tr('Notifications'),
      description: tr('Choisissez ce qui vous prévient, et où. Ces réglages '
          'suivent votre compte sur tous vos appareils.'),
      fill: true,
      inlineDescription: true,
      maxWidth: SettingsPage.cardsMaxWidth,
      onRefresh: _model.load,
      children: [
        if (!_model.supported)
          const NoticeSettingsUnsupported()
        else if (settings == null)
          _model.error == null
              ? const SettingsLoading()
              : NoticeSettingsFailure(
                  error: _model.error!, onRetry: _model.load)
        else ...[
          NoticeGroupCard(model: _model),
          NoticeLevelPicker(model: _model),
          SettingsCardRow(
            children: [
              NoticeDevicesCard(model: _model),
              NoticeMomentCard(model: _model),
            ],
          ),
          kinds,
        ],
        // Les comptes dont le serveur ne tient pas encore ces réglages :
        // l'appareil les relève lui-même, avec ses propres interrupteurs.
        if (NewEpisodeAlerts.supported)
          ValueListenableBuilder(
            valueListenable: PushNotifications.following,
            builder: (context, following, _) {
              final accounts = context.read<ApiClient>().servers.accounts;
              return accounts.every((a) => following.contains(a.id))
                  ? const SizedBox.shrink()
                  : const NewEpisodeAlertsGroup();
            },
          ),
      ],
    );
  }
}
