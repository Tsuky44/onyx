import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../providers/auth_provider.dart';
import '../../screens/remote/remote_control_screen.dart';
import '../../services/remote_control_inbox.dart';
import '../../theme/app_icons.dart';
import 'send_to_device_sheet.dart';

/// Le bouton « Lire sur un autre appareil » d'une fiche.
class SendToDeviceButton extends StatelessWidget {
  const SendToDeviceButton({
    super.key,
    required this.mediaId,
    this.title,
    this.resumeAt,
  });

  final int mediaId;

  /// Le titre rappelé sous « Lire sur… ».
  final String? title;

  /// Où en est le compte : la feuille propose alors de reprendre ou de
  /// repartir du début.
  final Duration? resumeAt;

  Future<void> _open(BuildContext context) async {
    final api = context.read<AuthProvider>().apiClient;
    final navigator = Navigator.of(context, rootNavigator: true);
    final result = await showSendToDeviceSheet(context,
        api: api,
        mediaId: mediaId,
        title: title,
        resumeAt: resumeAt,
        anchor: context);
    if (result == null || !navigator.mounted) return;
    await connectAndOpenRemoteControl(navigator,
        api: api,
        device: result.device,
        expectedMediaId: result.sent ? mediaId : null);
  }

  @override
  Widget build(BuildContext context) {
    // Sans boîte (lien de partage, test d'écran), il n'y a ni compte ni
    // appareils à qui envoyer.
    if (RemoteControlInbox.instance == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: tr('Lire sur un autre appareil'),
      icon: const Icon(AppIcons.sendToDevice),
      onPressed: () => _open(context),
    );
  }
}
