import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../services/api_client.dart';
import '../../services/remote_session.dart';
import '../../theme/app_colors.dart';
import '../../tv/tv_mode.dart';
import 'glass_chrome.dart';
import 'remote_device_info.dart';
import 'remote_tv_picker.dart';

/// Ouvre « Piloter un appareil » pour la session de l'app. Rien sans session
/// (une télé, un test qui n'en monte pas).
Future<void> openRemoteTvPicker(BuildContext context) async {
  final session = RemoteSession.instance;
  final api = Provider.of<ApiClient?>(context, listen: false);
  if (session == null || api == null) return;
  await showRemoteTvPicker(context, session: session, api: api);
}

/// L'icône de l'appareil piloté dans les barres du haut, tant qu'il est
/// connecté
/// (docs/telecommande-telephone.md, 5.3) : on sait que les lectures partent
/// là-bas, et un appui rouvre la fenêtre. Rien sinon, ni sur une télé.
class RemoteTvButton extends StatelessWidget {
  const RemoteTvButton({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    final session = RemoteSession.instance;
    if (session == null || TvScope.of(context)) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final device = session.device;
        if (device == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Tooltip(
            message: tr('Appareil piloté : {0}', [remoteDeviceName(device)]),
            child: Semantics(
              button: true,
              label: tr('Appareil piloté : {0}', [remoteDeviceName(device)]),
              excludeSemantics: true,
              child: GlassIconButton(
                size: size,
                onTap: () => openRemoteTvPicker(context),
                child: Icon(
                  remoteDeviceIcon(device),
                  size: size * 0.5,
                  // Joignable ou pas, d'un coup d'œil.
                  color: session.reachable
                      ? AppColors.accent
                      : AppColors.textMuted,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
