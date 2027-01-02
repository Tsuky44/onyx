import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../services/api_client.dart';
import 'settings_ui.dart';

/// Demande à un administrateur s'il déconnecte vraiment cet appareil.
Future<bool> confirmRevokeDevice(
        BuildContext context, ConnectedDevice device) =>
    confirmSettingsAction(
      context,
      title: tr('Déconnecter {0} ?', [device.displayName]),
      message: tr(
          '{0} devra se reconnecter sur cet appareil. Une lecture en '
          'cours s’arrêtera.',
          [device.username]),
      confirmLabel: tr('Déconnecter'),
    );

/// Déconnecte l'appareil et dit ce qui s'est passé. L'appelant relit sa liste
/// dans tous les cas : un échec vient souvent d'une session déjà fermée.
Future<void> revokeDevice(BuildContext context, ConnectedDevice device) async {
  try {
    await context.read<ApiClient>().revokeAnyDevice(device.id);
    if (context.mounted) {
      showSettingsSnack(context, tr('{0} déconnecté.', [device.displayName]));
    }
  } catch (e) {
    if (context.mounted) {
      showSettingsSnack(
          context, settingsErrorText(e, tr('Échec de la déconnexion.')),
          error: true);
    }
  }
}
