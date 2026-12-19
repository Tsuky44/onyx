import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../services/api_client.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_type.dart';
import '../../utils/app_platform.dart';
import '../../utils/on_screen.dart';
import 'adaptive_panel.dart';
import 'device_picker_row.dart';
import 'empty_state.dart';
import 'remote_device_info.dart';

/// La ligne « Ce téléphone » en tête du sélecteur.
class DevicePickerHere {
  const DevicePickerHere({
    required this.status,
    this.selected = false,
    this.onTap,
  });

  final String status;
  final bool selected;
  final VoidCallback? onTap;
}

/// La question posée dans la ligne avant d'y lancer : remplacer ce qu'un
/// appareil lit, ou passer sur un appareil dont quelqu'un d'autre se sert.
typedef DevicePickerConfirm = ({String question, String action});

/// Le sélecteur d'appareil, commun à « Piloter un appareil »
/// (`remote_tv_picker.dart`) et à « Lire sur… » (`send_to_device_sheet.dart`) :
/// la liste des appareils du compte, relue toutes les 4 s, cet appareil-ci en
/// tête, ceux où Onyx est ouvert ensuite, ceux de chaque enfant du compte sous
/// son nom, les autres repliés en bas. Seuls l'en-tête et ce que fait un toucher
/// changent d'un usage à l'autre.
class DevicePicker extends StatefulWidget {
  const DevicePicker({
    super.key,
    required this.api,
    required this.title,
    required this.statusOf,
    required this.onPick,
    required this.outdatedMessage,
    required this.offlineHint,
    this.subtitle,
    this.header,
    this.here,
    this.selectedId,
    this.trailingOf,
    this.confirmOf,
    this.footer,
  });

  final ApiClient api;
  final String title;
  final String? subtitle;

  /// Sous le titre : le choix « Reprendre / Depuis le début ».
  final Widget? header;
  final DevicePickerHere? here;
  final String Function(RemoteDevice device) statusOf;

  /// Lance l'action d'un toucher ; rend le message à montrer en cas
  /// d'échec, nul sinon (l'appelant ferme alors la fenêtre).
  final Future<String?> Function(RemoteDevice device) onPick;
  final int? selectedId;
  final Widget? Function(RemoteDevice device)? trailingOf;
  final DevicePickerConfirm? Function(RemoteDevice device)? confirmOf;
  final Widget? footer;

  /// Le serveur ne connaît pas la route des appareils (404).
  final String outdatedMessage;

  /// Sous « N appareils hors ligne ».
  final String offlineHint;

  @override
  State<DevicePicker> createState() => _DevicePickerState();
}

/// « Ce téléphone », « Cette tablette », « Cet ordinateur » : ce que la
/// personne tient en main.
String thisDeviceLabel(BuildContext context) {
  if (AppPlatform.isWeb) return tr('Ce navigateur');
  if (_handheld(context)) {
    return MediaQuery.sizeOf(context).shortestSide < 600
        ? tr('Ce téléphone')
        : tr('Cette tablette');
  }
  return tr('Cet ordinateur');
}

/// Range [device] avec les appareils où Onyx est ouvert : ceux qu'un
/// toucher atteint. [selectedId], celui qu'on pilote, y reste même quand il
/// ne répond plus, pour s'en déconnecter ; les autres vont dans « hors
/// ligne », où le toucher ne mènerait à rien.
bool devicePickerIsOnline(RemoteDevice device, {int? selectedId}) =>
    device.reachable || device.id == selectedId;

// La plateforme du thème plutôt que celle du système : un test la fixe.
bool _handheld(BuildContext context) => switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };

/// Où en est ce que l'appareil lit, de 0 à 1 ; nul s'il ne lit rien.
double? remotePlayingProgress(RemoteDevice device) {
  final playing = device.playing;
  if (playing == null || playing.duration <= Duration.zero) return null;
  return playing.position.inMilliseconds / playing.duration.inMilliseconds;
}

class _DevicePickerState extends State<DevicePicker>
    with OnScreenState<DevicePicker> {
  /// Un appareil où l'on ouvre Onyx apparaît sans rouvrir la fenêtre, et
  /// celui qu'on ferme s'en va.
  static const Duration _refreshEvery = Duration(seconds: 4);

  List<RemoteDevice>? _devices;
  String? _error;
  String? _pickError;
  int? _picking;
  int? _confirming;
  bool _showOffline = false;
  Timer? _timer;
  bool _loading = false;

  @override
  void didChangeOnScreen(bool onScreen) {
    _timer?.cancel();
    if (!onScreen) return;
    unawaited(_load());
    _timer = Timer.periodic(_refreshEvery, (_) => unawaited(_load()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final devices = await widget.api.listRemoteDevices(children: true);
      if (mounted) {
        setState(() {
          _devices = devices;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('DevicePicker: list: $e');
      if (!mounted) return;
      final outdated = e is DioException && e.response?.statusCode == 404;
      // Une relecture manquée garde la liste déjà là.
      if (_devices == null) {
        setState(() => _error = outdated
            ? widget.outdatedMessage
            : tr('Impossible de chercher vos appareils.'));
      }
    } finally {
      _loading = false;
    }
  }

  void _tap(RemoteDevice device) {
    if (_picking != null) return;
    if (widget.confirmOf?.call(device) != null && _confirming != device.id) {
      setState(() => _confirming = device.id);
      return;
    }
    unawaited(_pick(device));
  }

  Future<void> _pick(RemoteDevice device) async {
    setState(() {
      _picking = device.id;
      _confirming = null;
      _pickError = null;
    });
    final error = await widget.onPick(device);
    if (!mounted) return;
    setState(() {
      _picking = null;
      _pickError = error;
    });
    // L'appareil a pu se fermer entre-temps : la liste le dira.
    if (error != null) unawaited(_load());
  }

  bool _online(RemoteDevice device) =>
      devicePickerIsOnline(device, selectedId: widget.selectedId);

  @override
  Widget build(BuildContext context) {
    final panel = AdaptivePanelScope.isPanel(context);
    final subtitle = widget.subtitle;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, panel ? 18 : 0, 20, 4),
              child: Text(
                widget.title,
                style: const TextStyle(
                    fontSize: AppType.title3, fontWeight: FontWeight.w700),
              ),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  subtitle,
                  style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppType.subhead,
                      height: 1.45),
                ),
              ),
            if (widget.header != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: widget.header,
              ),
            if (_pickError != null) _PickError(_pickError!),
            const SizedBox(height: 4),
            // Les rangées peignent leur encre sur ce calque, pas sous le fond
            // de la feuille ou du panneau.
            Flexible(
              child: Material(type: MaterialType.transparency, child: _body()),
            ),
            if (widget.footer != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: widget.footer,
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final devices = _devices;
    if (devices == null) {
      if (_error != null) {
        return SingleChildScrollView(
          child: ErrorStateView(
            message: _error!,
            onRetry: () {
              setState(() => _error = null);
              unawaited(_load());
            },
          ),
        );
      }
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
      );
    }
    final online = [
      for (final d in devices)
        if (_online(d)) d
    ];
    final offline = [
      for (final d in devices)
        if (!_online(d)) d
    ];
    // Par enfant, dans l'ordre du serveur. La même télé peut être dans les deux
    // listes : touchée sous le nom de l'enfant, elle lit sur son profil.
    final own = [
      for (final d in online)
        if (d.child == null) d
    ];
    final ofChildren = <int, List<RemoteDevice>>{};
    for (final d in online) {
      if (d.child case final child?) (ofChildren[child.id] ??= []).add(d);
    }
    final here = widget.here;
    // Douze appareils au plus par compte : rien à construire paresseusement.
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (here != null) ...[
            DevicePickerSection(tr('Cet appareil')),
            DevicePickerRow(
              icon: _handheld(context) ? AppIcons.phone : AppIcons.computer,
              name: thisDeviceLabel(context),
              status: here.status,
              selected: here.selected,
              trailing: here.selected
                  ? const Icon(AppIcons.check, color: AppColors.accent)
                  : null,
              onTap: here.onTap,
            ),
          ],
          if (own.isNotEmpty || ofChildren.isEmpty)
            DevicePickerSection(tr('Onyx ouvert · {0}', [own.length])),
          if (online.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Text(
                tr('Aucun autre appareil ouvert. Ouvrez Onyx sur une télé, un '
                    'ordinateur ou un autre téléphone connecté à ce compte : '
                    'il apparaîtra ici tout seul.'),
                style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                    height: 1.45),
              ),
            ),
          for (final d in own) _spaced(_row(d)),
          for (final devices in ofChildren.values) ...[
            DevicePickerSection(tr('Appareils de {0} · {1}',
                [devices.first.child!.username, devices.length])),
            for (final d in devices) _spaced(_row(d)),
          ],
          if (offline.isNotEmpty) ...[
            const SizedBox(height: 4),
            _OfflineToggle(
              count: offline.length,
              hint: widget.offlineHint,
              open: _showOffline,
              onTap: () => setState(() => _showOffline = !_showOffline),
            ),
            if (_showOffline)
              for (final d in offline)
                DevicePickerRow(
                  icon: remoteDeviceIcon(d),
                  name: switch (d.child) {
                    final child? => tr(
                        '{0} · {1}', [remoteDeviceName(d), child.username]),
                    null => remoteDeviceName(d),
                  },
                  status: tr('Ouvrez Onyx sur cet appareil'),
                ),
          ],
        ],
      ),
    );
  }

  static Widget _spaced(Widget row) =>
      Padding(padding: const EdgeInsets.only(bottom: 4), child: row);

  Widget _row(RemoteDevice device) {
    final confirm =
        _confirming == device.id ? widget.confirmOf?.call(device) : null;
    return DevicePickerRow(
      icon: remoteDeviceIcon(device),
      name: remoteDeviceName(device),
      status: widget.statusOf(device),
      warning: device.otherProfile,
      progress: remotePlayingProgress(device),
      selected: device.id == widget.selectedId ||
          device.id == _picking ||
          confirm != null,
      busy: _picking == device.id,
      trailing: widget.trailingOf?.call(device),
      onTap: () => _tap(device),
      below: confirm == null
          ? null
          : _Confirm(
              confirm: confirm,
              onCancel: () => setState(() => _confirming = null),
              onConfirm: () => unawaited(_pick(device)),
            ),
    );
  }
}

class _PickError extends StatelessWidget {
  const _PickError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.error.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(message,
              style: const TextStyle(
                  fontSize: AppType.subhead,
                  height: 1.45,
                  color: AppColors.textPrimary)),
        ),
      ),
    );
  }
}

class _Confirm extends StatelessWidget {
  const _Confirm({
    required this.confirm,
    required this.onCancel,
    required this.onConfirm,
  });

  final DevicePickerConfirm confirm;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Aligné sur le nom, après la tuile d'icône.
      padding: const EdgeInsets.fromLTRB(70, 0, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(confirm.question,
              style: const TextStyle(fontSize: AppType.subhead, height: 1.45)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(onPressed: onCancel, child: Text(tr('Annuler'))),
              FilledButton(
                  autofocus: true,
                  onPressed: onConfirm,
                  child: Text(confirm.action)),
            ],
          ),
        ],
      ),
    );
  }
}

class _OfflineToggle extends StatelessWidget {
  const _OfflineToggle({
    required this.count,
    required this.hint,
    required this.open,
    required this.onTap,
  });

  final int count;
  final String hint;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      expanded: open,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trPlural(count, '{0} appareil hors ligne',
                          '{0} appareils hors ligne'),
                      style: const TextStyle(
                          fontSize: AppType.subhead,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(hint,
                        style: const TextStyle(
                            fontSize: AppType.subhead,
                            color: AppColors.textSecondary)),
                  ],
                ),
              ),
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: AppMotion.move(context),
                curve: AppMotion.curve,
                child: const Icon(AppIcons.expand,
                    size: 18, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
