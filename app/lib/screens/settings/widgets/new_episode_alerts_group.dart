import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/push_offer.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/new_episodes/new_episode_alerts.dart';
import '../../../services/push/push_notifications.dart';
import 'settings_ui.dart';

/// Les réglages des notifications : nouveaux épisodes (ADR-0059), pour un
/// administrateur nouvelles demandes (ADR-0077), et le sort de ses propres
/// demandes et l'idée du soir là où un serveur sait les dire (ADR 2026-12-24 et
/// 2026-12-25).
///
/// N'est monté que là où [NewEpisodeAlerts.supported] est vrai : un
/// interrupteur sans effet sur un téléviseur serait une promesse non tenue.
class NewEpisodeAlertsGroup extends StatelessWidget {
  const NewEpisodeAlertsGroup({super.key});

  Future<void> _toggle(
    BuildContext context,
    Future<bool> Function(bool) set,
    bool value,
  ) async {
    final granted = await set(value);
    if (granted || !context.mounted) return;
    showSettingsSnack(
      context,
      tr('Les notifications d’Onyx sont bloquées dans les réglages du '
          'système.'),
      error: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Le serveur ne rend le flux des demandes qu'à `manage_settings` : ailleurs
    // l'interrupteur ne commanderait rien.
    final permissions = context.watch<AuthProvider>().currentUser?.permissions;
    final admin = permissions?.manageSettings ?? false;
    return ListenableBuilder(
      listenable: Listenable.merge([
        NewEpisodeAlerts.enabled,
        NewEpisodeAlerts.requestsEnabled,
        PushNotifications.myRequestsEnabled,
        PushNotifications.tonightEnabled,
        PushNotifications.offered,
      ]),
      builder: (context, _) => SettingsGroup(
        icon: Icons.notifications_none_rounded,
        title: tr('Notifications'),
        children: [
          SettingsSwitchTile(
            title: tr('Nouveaux épisodes'),
            subtitle:
                tr('Une notification quand un épisode sort pour une série '
                    'que vous suivez, sur tous vos serveurs. L’appareil les '
                    'interroge de temps en temps, même app fermée.'),
            value: NewEpisodeAlerts.enabled.value,
            onChanged: (value) =>
                _toggle(context, NewEpisodeAlerts.setEnabled, value),
          ),
          if (admin)
            SettingsSwitchTile(
              title: tr('Nouvelles demandes'),
              subtitle: tr('Une notification quand un compte demande un film '
                  'ou une série, avec son nom et les saisons voulues. '
                  'Réservé aux administrateurs.'),
              value: NewEpisodeAlerts.requestsEnabled.value,
              onChanged: (value) =>
                  _toggle(context, NewEpisodeAlerts.setRequestsEnabled, value),
            ),
          if ((permissions?.requestMedia ?? false) &&
              PushNotifications.offered.value.contains(PushOffer.requestUpdate))
            SettingsSwitchTile(
              title: tr('Mes demandes'),
              subtitle: tr('Une notification quand votre demande est acceptée, '
                  'refusée ou disponible.'),
              value: PushNotifications.myRequestsEnabled.value,
              onChanged: (value) => _toggle(
                  context, PushNotifications.setMyRequestsEnabled, value),
            ),
          if (PushNotifications.offered.value.contains(PushOffer.tonightIdea))
            SettingsSwitchTile(
              title: tr('Idées pour ce soir'),
              subtitle: tr('Un film de votre serveur que vous n’avez pas vu, '
                  'choisi d’après ce que vous regardez. Une notification par '
                  'jour, vers 19 h.'),
              value: PushNotifications.tonightEnabled.value,
              onChanged: (value) =>
                  _toggle(context, PushNotifications.setTonightEnabled, value),
            ),
        ],
      ),
    );
  }
}
