import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../screens/remote/remote_control_screen.dart';
import '../../services/api_client.dart';
import '../../services/remote_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../utils/on_screen.dart';
import 'adaptive_panel.dart';
import 'empty_state.dart';
import 'remote_device_info.dart';

/// « Piloter un appareil » : les autres appareils du compte où Onyx est
/// ouvert, télé, ordinateur ou téléphone, d'où qu'on soit
/// (docs/telecommande-telephone.md, 5.2). En toucher un le connecte : les
/// lectures demandées partent ensuite sur lui.
Future<void> showRemoteTvPicker(
  BuildContext context, {
  required RemoteSession session,
  required ApiClient api,
}) {
  return showAdaptivePanel<void>(
    context,
    centered: true,
    width: 420,
    estimatedHeight: 420,
    sheetColor: AppColors.surfaceElevated,
    dragHandle: true,
    builder: (_) => RemoteTvPicker(session: session, api: api),
  );
}

/// Ce que la ligne d'un appareil dit de lui.
String remoteTargetStatus(RemoteDevice device, {required bool connected}) {
  if (connected) {
    return device.reachable
        ? tr('Connecté')
        : tr('Ne répond pas pour l’instant');
  }
  if (device.otherProfile) return tr('Utilisé par quelqu’un d’autre');
  final playing = device.playing;
  if (playing != null) {
    return tr('En lecture : {0}', [remotePlayingTitle(playing)]);
  }
  return tr('Prêt');
}

/// Les appareils de la liste : ceux où Onyx est ouvert, quels qu'ils soient.
/// Un appareil éteint ou sans Onyx lancé n'y figure pas : le toucher ne
/// mènerait à rien. Seul [connectedId], celui qu'on pilote, reste même
/// quand il ne répond plus, pour s'en déconnecter.
List<RemoteDevice> remoteTargetsOf(List<RemoteDevice> devices,
        {int? connectedId}) =>
    [
      for (final d in devices)
        if (d.reachable || d.id == connectedId) d,
    ];

class RemoteTvPicker extends StatefulWidget {
  const RemoteTvPicker({super.key, required this.session, required this.api});

  final RemoteSession session;
  final ApiClient api;

  @override
  State<RemoteTvPicker> createState() => _RemoteTvPickerState();
}

class _RemoteTvPickerState extends State<RemoteTvPicker>
    with OnScreenState<RemoteTvPicker> {
  /// Un appareil où l'on ouvre Onyx apparaît sans rouvrir la fenêtre, et
  /// celui qu'on ferme s'en va.
  static const Duration _refreshEvery = Duration(seconds: 4);

  List<RemoteDevice>? _devices;
  String? _error;
  String? _connectError;
  int? _connecting;
  Timer? _timer;
  bool _loading = false;

  RemoteSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
  }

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
    _session.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final devices = await widget.api.listRemoteDevices();
      if (mounted) {
        setState(() {
          _devices = remoteTargetsOf(devices, connectedId: _session.device?.id);
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('RemoteTvPicker: list: $e');
      if (!mounted) return;
      final outdated = e is DioException && e.response?.statusCode == 404;
      // Une relecture manquée garde la liste déjà là.
      if (_devices == null) {
        setState(() => _error = outdated
            ? tr('Mettez à jour le serveur Onyx pour piloter un appareil.')
            : tr('Impossible de chercher vos appareils.'));
      }
    } finally {
      _loading = false;
    }
  }

  Future<void> _connect(RemoteDevice device) async {
    if (_connecting != null) return;
    if (_session.device?.id == device.id) {
      _openRemote();
      return;
    }
    setState(() {
      _connecting = device.id;
      _connectError = null;
    });
    try {
      await _session.connect(device);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(SnackBar(
        content: Text(tr('Les lectures se lancent maintenant sur {0}.',
            [remoteDeviceName(device)])),
      ));
    } on RemoteSessionException catch (e) {
      if (mounted) setState(() => _connectError = e.message);
    } catch (e) {
      debugPrint('RemoteTvPicker: connect: $e');
      if (mounted) {
        setState(() => _connectError = tr('La connexion n’a pas abouti. '
            'Réessayez.'));
      }
    } finally {
      if (mounted) setState(() => _connecting = null);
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
    final panel = AdaptivePanelScope.isPanel(context);
    final connected = _session.device;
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
                tr('Piloter un appareil'),
                style: const TextStyle(
                    fontSize: AppType.title3, fontWeight: FontWeight.w700),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                tr('Les films et les épisodes que vous lancez ici passent sur '
                    'l’appareil choisi.'),
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: AppType.caption),
              ),
            ),
            if (_connectError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_connectError!,
                      style: const TextStyle(color: AppColors.textSecondary)),
                ),
              ),
            // Les rangées peignent leur encre sur ce calque, pas sous le fond
            // de la feuille ou du panneau.
            Flexible(
              child: Material(type: MaterialType.transparency, child: _body()),
            ),
            if (connected != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: [
                    TextButton.icon(
                      onPressed: _openRemote,
                      icon: const Icon(AppIcons.devices),
                      label: Text(tr('Télécommande')),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _disconnect,
                      child: Text(tr('Arrêter de piloter')),
                    ),
                  ],
                ),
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
    if (devices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Text(
          tr('Aucun appareil pour l’instant. Ouvrez Onyx sur une télé, un '
              'ordinateur ou un autre téléphone où ce compte est connecté : '
              'il apparaîtra ici.'),
          style: const TextStyle(color: AppColors.textSecondary, height: 1.45),
        ),
      );
    }
    // Quelques appareils au plus : rien à construire paresseusement.
    return SingleChildScrollView(
      child: Column(children: [for (final d in devices) _row(d)]),
    );
  }

  Widget _row(RemoteDevice device) {
    final connected = _session.device?.id == device.id;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(remoteDeviceIcon(device),
          color: connected ? AppColors.accent : null),
      title: Text(remoteDeviceName(device),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(remoteTargetStatus(device, connected: connected),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: _connecting == device.id
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : connected
              ? const Icon(AppIcons.check, color: AppColors.accent)
              : null,
      onTap: () => unawaited(_connect(device)),
    );
  }
}
