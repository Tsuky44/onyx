import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../services/new_episodes/new_episode_alerts.dart';
import '../../../services/notifications/onyx_notifications.dart';
import '../../../services/push/push_notifications.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../widgets/settings_pick_dialog.dart';
import '../widgets/settings_ui.dart';
import 'notice_settings_model.dart';

/// Le groupe du compte, et de quoi y revenir quand on s'en est écarté.
class NoticeGroupCard extends StatelessWidget {
  const NoticeGroupCard({super.key, required this.model});

  final AccountNoticeSettings model;

  @override
  Widget build(BuildContext context) {
    final settings = model.settings!;
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      child: Row(
        children: [
          const Icon(AppIcons.people,
              size: 20, color: AppColors.textSecondary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Votre groupe : {0}',
                      [noticeGroupName(settings.groupName)]),
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  !settings.canAdjust
                      ? tr('Votre administrateur a choisi ces réglages pour '
                          'vous')
                      : settings.custom
                          ? tr('Vous avez changé des réglages pour vous seul')
                          : tr('Vous utilisez les réglages du groupe'),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                  ),
                ),
              ],
            ),
          ),
          if (settings.canAdjust && settings.custom) ...[
            const SizedBox(width: 12),
            TvFocusable(
              focusScale: 1,
              onSelect: model.backToGroup,
              child: FilledButton.tonal(
                onPressed: model.backToGroup,
                child: Text(tr('Revenir au groupe')),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Les téléphones du compte. Un ordinateur ou un navigateur n'y est pas : il
/// reçoit par l'app ouverte, sans abonnement.
class NoticeDevicesCard extends StatelessWidget {
  const NoticeDevicesCard({super.key, required this.model});

  final AccountNoticeSettings model;

  Future<void> _allow(BuildContext context) async {
    if (!await OnyxNotifications.requestPermission()) {
      if (context.mounted) {
        showSettingsSnack(
          context,
          tr('Les notifications d’Onyx sont bloquées dans les réglages du '
              'système.'),
          error: true,
        );
      }
      return;
    }
    await PushNotifications.refresh();
    await model.load();
  }

  @override
  Widget build(BuildContext context) {
    final settings = model.settings!;
    final here = settings.devices.any((device) => device.current);
    final missing =
        settings.push && !here && NewEpisodeAlerts.supported;
    return SettingsGroup(
      title: tr('Vos appareils'),
      footer: tr('Un ordinateur, un navigateur ou un téléviseur les montre '
          'dans l’app ouverte et dans la cloche.'),
      children: [
        if (!settings.push)
          SettingsEmptyNote(
              tr('Votre serveur n’envoie pas de notifications aux '
                  'téléphones.'))
        else if (settings.devices.isEmpty && !missing)
          SettingsEmptyNote(
              tr('Ouvrez Onyx sur votre téléphone pour l’ajouter ici.')),
        for (final device in settings.devices)
          SettingsSwitchTile(
            icon: AppIcons.phone,
            title: device.name,
            subtitle: !device.follows
                ? tr('App à mettre à jour pour suivre ces réglages')
                : device.current
                    ? tr('Cet appareil, reçoit tout de suite')
                    : tr('Reçoit tout de suite'),
            value: device.enabled,
            onChanged: (value) => model.setDevice(device, value),
          ),
        if (missing)
          SettingsTile(
            icon: AppIcons.phone,
            title: tr('Recevoir sur cet appareil'),
            subtitle: tr('Il ne reçoit encore rien de ce serveur.'),
            onTap: () => _allow(context),
          ),
      ],
    );
  }
}

/// Quand prévenir : la nuit, pendant un film, une fois par titre.
class NoticeMomentCard extends StatelessWidget {
  const NoticeMomentCard({super.key, required this.model});

  final AccountNoticeSettings model;

  Future<void> _pick(BuildContext context, {required bool from}) async {
    final personal = model.settings!.personal;
    final current = from ? personal.quietFrom : personal.quietTo;
    final picked = await pickSettingsOption<String>(
      context,
      title: from ? tr('Début du silence') : tr('Fin du silence'),
      current: current,
      options: [
        for (var half = 0; half < 48; half++)
          if ('${(half ~/ 2).toString().padLeft(2, '0')}:'
                  '${half.isEven ? '00' : '30'}'
              case final hour)
            (hour, hour),
      ],
    );
    if (picked == null) return;
    model.change(from
        ? model.settings!.personal.copyWith(quietFrom: picked)
        : model.settings!.personal.copyWith(quietTo: picked));
  }

  @override
  Widget build(BuildContext context) {
    final personal = model.settings!.personal;
    return SettingsGroup(
      title: tr('Au bon moment'),
      children: [
        SettingsSwitchTile(
          icon: AppIcons.moon,
          title: tr('Silence de {0} à {1}',
              [personal.quietFrom, personal.quietTo]),
          subtitle: tr('Tout attend dans la cloche, sauf la sécurité'),
          value: personal.quietOn,
          onChanged: (value) =>
              model.change(personal.copyWith(quietOn: value)),
        ),
        if (personal.quietOn)
          Row(
            children: [
              Expanded(
                child: SettingsTile(
                  title: tr('Début'),
                  compactTrailing: true,
                  trailing: Text(personal.quietFrom),
                  onTap: () => _pick(context, from: true),
                ),
              ),
              Expanded(
                child: SettingsTile(
                  title: tr('Fin'),
                  compactTrailing: true,
                  trailing: Text(personal.quietTo),
                  onTap: () => _pick(context, from: false),
                ),
              ),
            ],
          ),
        SettingsSwitchTile(
          icon: AppIcons.movie,
          title: tr('Pas pendant un film'),
          subtitle: tr('Un seul résumé quand la lecture se termine'),
          value: personal.notDuringFilm,
          onChanged: (value) =>
              model.change(personal.copyWith(notDuringFilm: value)),
        ),
        SettingsSwitchTile(
          icon: AppIcons.package,
          title: tr('Regrouper par titre'),
          subtitle: tr('Une demande garde une seule notification, qui évolue'),
          value: personal.groupByTitle,
          onChanged: (value) =>
              model.change(personal.copyWith(groupByTitle: value)),
        ),
      ],
    );
  }
}
