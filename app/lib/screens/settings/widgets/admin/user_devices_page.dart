import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../../../widgets/global/empty_state.dart';
import '../device_revoke.dart';
import '../device_tile.dart';
import '../settings_labeled_group.dart';
import '../settings_ui.dart';

/// Les appareils d'un seul compte, ouverts depuis sa fiche sur un téléphone.
class UserDevicesPage extends StatefulWidget {
  const UserDevicesPage({super.key, required this.user});

  final User user;

  @override
  State<UserDevicesPage> createState() => _UserDevicesPageState();
}

class _UserDevicesPageState extends State<UserDevicesPage> {
  List<ConnectedDevice>? _devices;
  String? _error;
  int? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final devices = await context.read<ApiClient>().getAllDevices();
      if (!mounted) return;
      setState(() {
        _devices =
            devices.where((d) => d.userId == widget.user.id).toList();
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error =
          settingsErrorText(e, tr('Impossible de charger les appareils.')));
    }
  }

  Future<void> _revoke(ConnectedDevice device) async {
    if (!await confirmRevokeDevice(context, device) || !mounted) return;
    setState(() => _busy = device.id);
    await revokeDevice(context, device);
    if (!mounted) return;
    setState(() => _busy = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    final error = _error;
    final Widget body;
    if (error != null) {
      body = ErrorStateView(message: error, onRetry: _load);
    } else if (devices == null) {
      body = const SettingsLoading();
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
          children: [
            SettingsLabeledGroup(
              label: trPlural(
                  devices.length, '{0} appareil', '{0} appareils'),
              dividerIndent: 64,
              children: [
                if (devices.isEmpty)
                  SettingsEmptyNote(tr('Aucun appareil connecté.')),
                for (final device in devices)
                  DeviceTile(
                    device: device,
                    busy: _busy == device.id,
                    onRevoke: device.isCurrent ? null : () => _revoke(device),
                  ),
              ],
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
          title: Text(tr('Appareils de {0}', [widget.user.username]))),
      body: body,
    );
  }
}
