import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../models/server_activity.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../widgets/admin/devices_master_detail.dart';
import '../widgets/device_tile.dart';
import '../widgets/settings_ui.dart';
import '../../../theme/app_type.dart';
import '../../../l10n/tr.dart';
import 'users_page.dart';

/// Toutes les sessions ouvertes sur le serveur, rangées par compte : en deux
/// volets sur un écran de bureau, un groupe par compte ailleurs.
class AdminDevicesPage extends StatefulWidget {
  const AdminDevicesPage({super.key});

  @override
  State<AdminDevicesPage> createState() => _AdminDevicesPageState();
}

class _AdminDevicesPageState extends State<AdminDevicesPage> {
  /// La largeur de page où le volet de droite (trois cinquièmes) tient deux
  /// appareils de 360 px côte à côte.
  static const double _twoPerRowFrom = 1220;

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
        _devices = devices;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error =
          settingsErrorText(e, tr('Impossible de charger les appareils.')));
    }
  }

  Future<void> _revoke(ConnectedDevice device) async {
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Déconnecter {0} ?', [device.displayName]),
      message:
          tr('{0} devra se reconnecter sur cet appareil. Une lecture en '
              'cours s’arrêtera.', [device.username]),
      confirmLabel: tr('Déconnecter'),
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = device.id);
    try {
      await context.read<ApiClient>().revokeAnyDevice(device.id);
      if (mounted) {
        showSettingsSnack(context, tr('{0} déconnecté.', [device.displayName]));
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Échec de la déconnexion.')),
            error: true);
      }
    }
    if (!mounted) return;
    setState(() => _busy = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    final isWide = SettingsLayout.maybeOf(context)?.isWide ?? false;

    return SettingsPage(
      fill: true,
      title: tr('Appareils'),
      description:
          tr('Chaque appareil connecté au serveur, pour chaque compte. '
              'Déconnectez celui que vous ne reconnaissez pas.'),
      onRefresh: _load,
      actions: [
        IconButton(
          tooltip: tr('Actualiser'),
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      children: [
        if (_error != null) SettingsBanner(_error!, tone: BannerTone.error),
        if (devices == null && _error == null)
          const SettingsLoading()
        else if (devices != null) ...[
          _stats(devices),
          if (devices.isEmpty)
            SettingsGroup(
                children: [SettingsEmptyNote(tr('Aucun appareil connecté.'))])
          else
            LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              if (isWide &&
                  !TvScope.of(context) &&
                  width >= UsersPage.masterDetailFrom) {
                return DevicesMasterDetail(
                  devices: devices,
                  busyId: _busy,
                  onRevoke: _revoke,
                  twoPerRow: width >= _twoPerRowFrom,
                );
              }
              return _stacked(devices);
            }),
        ],
      ],
    );
  }

  /// Chaque chiffre a sa précision : sans elle, la seule tuile qui en avait
  /// une dépassait des autres.
  Widget _stats(List<ConnectedDevice> devices) {
    final accounts = devices.map((d) => d.userId).toSet().length;
    final remote = devices.where((d) => d.isRemote).length;
    return StatGrid(children: [
      StatTile(
        icon: Icons.devices_rounded,
        label: tr('Sessions ouvertes'),
        value: '${devices.length}',
        hint: trPlural(accounts, 'sur {0} compte', 'sur {0} comptes'),
      ),
      StatTile(
        icon: Icons.circle,
        label: tr('Actifs maintenant'),
        value: '${devices.where((d) => d.isActiveNow).length}',
        color: AppColors.success,
        hint: tr('ces 5 dernières minutes'),
      ),
      StatTile(
        icon: Icons.public_rounded,
        label: tr('Hors du réseau local'),
        value: '$remote',
        color: remote > 0 ? AppColors.warning : AppColors.textMuted,
        hint: tr('depuis le démarrage'),
      ),
      StatTile(
        icon: Icons.bedtime_rounded,
        label: tr('Inactifs'),
        value: '${devices.where((d) => d.isIdle).length}',
        hint: tr('depuis {0} jours ou plus', [ConnectedDevice.idleDays]),
      ),
    ]);
  }

  /// Un groupe par compte, à la suite : le téléphone et le téléviseur.
  Widget _stacked(List<ConnectedDevice> devices) {
    final byUser = <String, List<ConnectedDevice>>{};
    for (final device in devices) {
      byUser.putIfAbsent(device.username, () => []).add(device);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in byUser.entries)
          SettingsGroup(
            title: entry.key,
            trailing: Text(
              trPlural(entry.value.length, '{0} appareil', '{0} appareils'),
              style: const TextStyle(
                  color: AppColors.textMuted, fontSize: AppType.footnote),
            ),
            children: [
              for (final device in entry.value)
                DeviceTile(
                  device: device,
                  busy: _busy == device.id,
                  onRevoke: device.isCurrent ? null : () => _revoke(device),
                ),
            ],
          ),
      ],
    );
  }
}
