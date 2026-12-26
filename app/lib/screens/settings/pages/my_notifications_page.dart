import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../navigation/settings_navigation.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../services/new_episodes/new_episode_alerts.dart';
import '../../../services/notices/notice_kind_look.dart';
import '../../../services/push/push_notifications.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/notices/notice_style.dart';
import '../notifications/notice_delivery_cards.dart';
import '../notifications/notice_group_parts.dart';
import '../notifications/notice_settings_model.dart';
import '../notifications/notice_settings_states.dart';
import '../settings_sections.dart';
import '../widgets/new_episode_alerts_group.dart';
import '../widgets/settings_ui.dart';

/// Ouvre « Mes notifications » par-dessus la page affichée : depuis « Mon
/// compte », la cloche ou une notification.
Future<void> openMyNotifications(BuildContext context) {
  // Ouverte des réglages, un lien vers les groupes y retourne ; d'ailleurs, il
  // les ouvre.
  final inSettings = SettingsLayout.maybeOf(context) != null;
  return pushSettingsSubpage(
    context,
    title: tr('Mes notifications'),
    builder: (_) => MyNotificationsPage(inSettings: inSettings),
  );
}

/// Ce que chaque compte règle pour lui : ses appareils et le bon moment. Ce
/// qu'il reçoit, son groupe le décide, et la page le montre (ADR
/// 2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes).
class MyNotificationsPage extends StatefulWidget {
  const MyNotificationsPage({super.key, this.inSettings = false});

  final bool inSettings;

  @override
  State<MyNotificationsPage> createState() => _MyNotificationsPageState();
}

class _MyNotificationsPageState extends State<MyNotificationsPage> {
  late final AccountNoticeSettings _model =
      AccountNoticeSettings(context.read<ApiClient>())..load();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _openGroups() {
    final layout = widget.inSettings ? SettingsLayout.maybeOf(context) : null;
    if (layout != null) {
      layout.openSection(SettingsSections.notifications);
    } else {
      openSettings(context, section: SettingsSections.notifications);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _model,
        builder: (context, _) => SettingsPage(
          title: tr('Mes notifications'),
          description: tr('Où et quand vous les recevez. Ces réglages suivent '
              'votre compte sur tous vos appareils.'),
          onRefresh: _model.load,
          children: [
            if (!_model.supported)
              const NoticeSettingsUnsupported()
            else if (_model.settings case final settings?) ...[
              NoticeDevicesCard(model: _model),
              NoticeMomentCard(model: _model),
              _Received(
                settings: settings,
                onGroups:
                    context.watch<AuthProvider>().permissions.manageUsers
                        ? _openGroups
                        : null,
              ),
            ] else if (_model.error case final error?)
              NoticeSettingsFailure(error: error, onRetry: _model.load)
            else
              const SettingsLoading(),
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
        ),
      );
}

/// Ce que le groupe du compte lui envoie, famille par famille.
class _Received extends StatelessWidget {
  const _Received({required this.settings, required this.onGroups});

  final NotificationSettings settings;

  /// Nul pour qui ne règle pas les groupes.
  final VoidCallback? onGroups;

  @override
  Widget build(BuildContext context) {
    final families = noticeFamilies([
      for (final kind in settings.kinds)
        if (kind.on) kind,
    ]);
    return SettingsGroup(
      title: tr('Ce que vous recevez'),
      subtitle: onGroups == null
          ? tr('Votre groupe : {0}. Un administrateur choisit ses '
              'notifications.', [noticeGroupName(settings.groupName)])
          : tr('Votre groupe : {0}', [noticeGroupName(settings.groupName)]),
      children: [
        if (families.isEmpty)
          SettingsEmptyNote(tr('Votre groupe ne reçoit aucune notification.')),
        for (final (category, kinds) in families)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(category.label, style: noticeHint),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 18,
                  runSpacing: 8,
                  children: [for (final kind in kinds) _Kind(kind)],
                ),
              ],
            ),
          ),
        if (onGroups != null)
          SettingsTile(
            icon: AppIcons.people,
            title: tr('Régler les groupes'),
            onTap: onGroups,
          ),
      ],
    );
  }
}

class _Kind extends StatelessWidget {
  const _Kind(this.kind);

  final NoticeKind kind;

  @override
  Widget build(BuildContext context) {
    final look = noticeKindLook(kind.kind);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(look.icon, size: 16, color: NoticeStyle.colorOf(look.tone)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            kind.label,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.subhead,
            ),
          ),
        ),
      ],
    );
  }
}
