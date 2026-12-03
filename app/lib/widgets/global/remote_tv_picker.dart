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

/// « Piloter une télé » : les télés où ce compte est connecté, d'où qu'on
/// soit (docs/telecommande-telephone.md, 5.2). En toucher une la connecte :
/// les lectures demandées partent ensuite sur elle.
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

/// Ce que la ligne d'une télé dit d'elle.
String remoteTvStatus(RemoteDevice device, {required bool connected}) {
  if (!device.reachable) return tr('Ouvrez Onyx sur cette télé');
  if (connected) return tr('Connectée');
  if (device.otherProfile) return tr('Utilisée par quelqu’un d’autre');
  final playing = device.playing;
  if (playing != null) {
    return tr('En lecture : {0}', [remotePlayingTitle(playing)]);
  }
  return tr('Prête');
}

/// Les télés de la liste, celles où Onyx est ouvert d'abord.
List<RemoteDevice> remoteTvsOf(List<RemoteDevice> devices) {
  final tvs = devices.where(remoteDeviceIsTv).toList();
  return [
    ...tvs.where((d) => d.reachable),
    ...tvs.where((d) => !d.reachable),
  ];
}

class RemoteTvPicker extends StatefulWidget {
  const RemoteTvPicker({super.key, required this.session, required this.api});

  final RemoteSession session;
  final ApiClient api;

  @override
  State<RemoteTvPicker> createState() => _RemoteTvPickerState();
}

class _RemoteTvPickerState extends State<RemoteTvPicker>
    with OnScreenState<RemoteTvPicker> {
  /// Une télé qu'on allume apparaît sans rouvrir la fenêtre.
  static const Duration _refreshEvery = Duration(seconds: 4);

  List<RemoteDevice>? _tvs;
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
          _tvs = remoteTvsOf(devices);
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('RemoteTvPicker: list: $e');
      if (!mounted) return;
      final outdated = e is DioException && e.response?.statusCode == 404;
      // Une relecture manquée garde la liste déjà là.
      if (_tvs == null) {
        setState(() => _error = outdated
            ? tr('Mettez à jour le serveur Onyx pour piloter une télé.')
            : tr('Impossible de chercher vos télés.'));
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
                tr('Piloter une télé'),
                style: const TextStyle(
                    fontSize: AppType.title3, fontWeight: FontWeight.w700),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                tr('Les films et les épisodes que vous lancez ici passent sur '
                    'la télé choisie.'),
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
                      child: Text(tr('Se déconnecter de la télé')),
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
    final tvs = _tvs;
    if (tvs == null) {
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
    if (tvs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Text(
          tr('Aucune télé pour l’instant. Ouvrez Onyx sur une télé où ce '
              'compte est connecté : elle apparaîtra ici.'),
          style: const TextStyle(color: AppColors.textSecondary, height: 1.45),
        ),
      );
    }
    // Quelques télés au plus : rien à construire paresseusement.
    return SingleChildScrollView(
      child: Column(children: [for (final tv in tvs) _row(tv)]),
    );
  }

  Widget _row(RemoteDevice device) {
    final connected = _session.device?.id == device.id;
    return ListTile(
      enabled: device.reachable || connected,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading:
          Icon(AppIcons.television, color: connected ? AppColors.accent : null),
      title: Text(remoteDeviceName(device),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(remoteTvStatus(device, connected: connected),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: _connecting == device.id
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : connected
              ? const Icon(AppIcons.check, color: AppColors.accent)
              : null,
      onTap: device.reachable || connected
          ? () => unawaited(_connect(device))
          : null,
    );
  }
}
