import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../theme/app_colors.dart';
import '../device_tile.dart';
import '../settings_ui.dart';
import 'admin_account_row.dart';

/// Ce qu'on garde des appareils d'un compte.
enum DeviceFilter {
  all,
  active,
  remote,
  idle;

  bool keeps(ConnectedDevice device) => switch (this) {
        DeviceFilter.all => true,
        DeviceFilter.active => device.isActiveNow,
        DeviceFilter.remote => device.isRemote,
        DeviceFilter.idle => device.isIdle,
      };

  String get label => switch (this) {
        DeviceFilter.all => tr('Tous'),
        DeviceFilter.active => tr('Actifs'),
        DeviceFilter.remote => tr('Distants'),
        DeviceFilter.idle => tr('Inactifs'),
      };
}

/// Les appareils sur un écran de bureau : les comptes à gauche, ceux du compte
/// choisi à droite, deux par ligne.
///
/// Remplace, sur un écran large, une seule colonne de tous les comptes à la
/// suite : il fallait passer les cinquante sessions du premier pour voir
/// celles du deuxième.
class DevicesMasterDetail extends StatefulWidget {
  const DevicesMasterDetail({
    super.key,
    required this.devices,
    required this.busyId,
    required this.onRevoke,
    required this.twoPerRow,
  });

  final List<ConnectedDevice> devices;
  final int? busyId;
  final ValueChanged<ConnectedDevice> onRevoke;

  /// La colonne de droite a la place de deux appareils côte à côte.
  final bool twoPerRow;

  /// Les lignes montrées avant « Afficher tout » : à peu près la hauteur d'une
  /// douzaine de comptes.
  static const int collapsedRows = 10;

  @override
  State<DevicesMasterDetail> createState() => _DevicesMasterDetailState();
}

class _DevicesMasterDetailState extends State<DevicesMasterDetail> {
  /// Nul : tous les comptes.
  late int? _userId = AdminAccountChoice.read(context);
  DeviceFilter _filter = DeviceFilter.all;
  bool _expanded = false;

  void _select(int? userId) {
    AdminAccountChoice.write(context, userId);
    setState(() {
      _userId = userId;
      _filter = DeviceFilter.all;
      _expanded = false;
    });
  }

  /// « 51 appareils · actif maintenant », d'après le dernier appareil vu.
  String _summary(List<ConnectedDevice> devices) {
    final count = trPlural(devices.length, '{0} appareil', '{0} appareils');
    if (devices.isEmpty) return count;
    final last = devices
        .map((d) => d.lastSeenAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    return [
      count,
      devices.any((d) => d.isActiveNow)
          ? tr('actif maintenant')
          : relativeTime(last),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final byUser = <int, List<ConnectedDevice>>{};
    for (final device in widget.devices) {
      byUser.putIfAbsent(device.userId, () => []).add(device);
    }
    // Le compte choisi n'a plus d'appareil (ou n'en a jamais eu) : on montre
    // tout le monde plutôt qu'une page vide.
    final userId = byUser.containsKey(_userId) ? _userId : null;
    final shown = userId == null ? widget.devices : byUser[userId]!;
    return SettingsCardColumns(
      flex: const [2, 3],
      alignBottoms: true,
      columns: [
        [_accounts(byUser, userId)],
        [_list(shown, userId)],
      ],
    );
  }

  Widget _accounts(Map<int, List<ConnectedDevice>> byUser, int? userId) {
    return SettingsCard(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AdminAccountRow(
            leading: const SettingsIcon(Icons.group_rounded),
            title: tr('Tous les comptes'),
            subtitle: trPlural(
                widget.devices.length, '{0} appareil', '{0} appareils'),
            selected: userId == null,
            onTap: () => _select(null),
          ),
          for (final MapEntry(key: id, value: devices) in byUser.entries)
            AdminAccountRow(
              leading:
                  UserAvatar(devices.first.username, size: 34, rounded: true),
              title: devices.first.username,
              subtitle: _summary(devices),
              selected: id == userId,
              onTap: () => _select(id),
              trailing: devices.any((d) => d.isActiveNow)
                  ? const Icon(Icons.circle, size: 8, color: AppColors.success)
                  : null,
            ),
        ],
      ),
    );
  }

  Widget _list(List<ConnectedDevice> devices, int? userId) {
    final kept = devices.where(_filter.keeps).toList();
    final perRow = widget.twoPerRow ? 2 : 1;
    final limit = DevicesMasterDetail.collapsedRows * perRow;
    final visible = _expanded ? kept : kept.take(limit).toList();

    Widget tile(ConnectedDevice device) => DeviceTile(
          device: device,
          showUser: userId == null,
          busy: widget.busyId == device.id,
          onRevoke: device.isCurrent ? null : () => widget.onRevoke(device),
        );

    return SettingsGroup(
      title: userId == null ? tr('Tous les comptes') : devices.first.username,
      subtitle: _summary(devices),
      trailing: SettingsSegmented<DeviceFilter>(
        value: _filter,
        options: [
          for (final filter in DeviceFilter.values)
            (
              filter,
              '${filter.label} · ${devices.where(filter.keeps).length}',
            ),
        ],
        onChanged: (filter) => setState(() {
          _filter = filter;
          _expanded = false;
        }),
      ),
      children: [
        if (kept.isEmpty)
          SettingsEmptyNote(tr('Aucun appareil dans ce filtre.'),
              icon: Icons.devices_rounded),
        for (var i = 0; i < visible.length; i += perRow)
          if (perRow == 1)
            tile(visible[i])
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: tile(visible[i])),
                Expanded(
                  child: i + 1 < visible.length
                      ? tile(visible[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
        if (visible.length < kept.length)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Center(
              child: TextButton(
                onPressed: () => setState(() => _expanded = true),
                child: Text(tr('Afficher tout ({0})', [kept.length])),
              ),
            ),
          ),
      ],
    );
  }
}
