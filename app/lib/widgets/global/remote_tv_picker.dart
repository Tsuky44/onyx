import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../screens/remote/remote_control_screen.dart';
import '../../services/api_client.dart';
import '../../services/remote_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import 'adaptive_panel.dart';
import 'device_picker.dart';
import 'device_picker_row.dart';
import 'remote_device_info.dart';

/// « Piloter un appareil » : les autres appareils du compte où Onyx est
/// ouvert, télé, ordinateur ou téléphone, d'où qu'on soit
/// (docs/telecommande-telephone.md, 5.2). En toucher un le connecte : les
/// lectures demandées partent ensuite sur lui. Toucher cet appareil-ci
/// arrête de piloter.
Future<void> showRemoteTvPicker(
  BuildContext context, {
  required RemoteSession session,
  required ApiClient api,
}) {
  return showAdaptivePanel<void>(
    context,
    centered: true,
    width: 420,
    estimatedHeight: 480,
    sheetColor: AppColors.surfaceElevated,
    dragHandle: true,
    builder: (_) => RemoteTvPicker(session: session, api: api),
  );
}

/// Ce que la ligne d'un appareil dit de lui.
String remoteTargetStatus(RemoteDevice device, {required bool connected}) {
  if (connected && !device.reachable) return tr('Ne répond pas pour l’instant');
  if (device.otherProfile) return tr('Utilisé par quelqu’un d’autre');
  final playing = device.playing;
  if (playing != null) {
    return tr('En lecture : {0}', [remotePlayingTitle(playing)]);
  }
  return connected ? tr('Connecté') : tr('Prêt');
}

class RemoteTvPicker extends StatefulWidget {
  const RemoteTvPicker({super.key, required this.session, required this.api});

  final RemoteSession session;
  final ApiClient api;

  @override
  State<RemoteTvPicker> createState() => _RemoteTvPickerState();
}

class _RemoteTvPickerState extends State<RemoteTvPicker> {
  RemoteSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<String?> _connect(RemoteDevice device) async {
    if (_session.device?.id == device.id) {
      _openRemote();
      return null;
    }
    try {
      await _session.connect(device);
      if (!mounted) return null;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(SnackBar(
        content: Text(tr('Les lectures se lancent maintenant sur {0}.',
            [remoteDeviceName(device)])),
      ));
      return null;
    } on RemoteSessionException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('RemoteTvPicker: connect: $e');
      return tr('La connexion n’a pas abouti. Réessayez.');
    }
  }

  void _openRemote() {
    final device = _session.device;
    final api = _session.api;
    if (device == null || api == null) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).pop();
    openRemoteControl(navigator, api: api, device: device);
  }

  void _disconnect() {
    _session.disconnect();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final connected = _session.device;
    return DevicePicker(
      api: widget.api,
      title: tr('Piloter un appareil'),
      subtitle: tr('Ce que vous lancez ici passe sur l’appareil choisi.'),
      here: DevicePickerHere(
        status: tr('Les lectures restent ici'),
        selected: connected == null,
        onTap: connected == null ? null : _disconnect,
      ),
      selectedId: connected?.id,
      statusOf: (d) => remoteTargetStatus(d, connected: d.id == connected?.id),
      trailingOf: (d) =>
          d.id == connected?.id ? DevicePickerBadge(tr('Piloté')) : null,
      onPick: _connect,
      outdatedMessage:
          tr('Mettez à jour le serveur Onyx pour piloter un appareil.'),
      offlineHint: tr('Ouvrez Onyx dessus pour les piloter'),
      footer: connected == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: _openRemote,
                  icon: const Icon(AppIcons.devices),
                  label: Text(tr('Ouvrir la télécommande')),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _disconnect,
                  child: Text(tr('Arrêter de piloter')),
                ),
              ],
            ),
    );
  }
}
