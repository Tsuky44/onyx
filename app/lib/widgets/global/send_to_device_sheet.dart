import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../services/api_client.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../utils/on_screen.dart';
import 'adaptive_panel.dart';
import 'empty_state.dart';
import 'remote_device_info.dart';

/// Ce que la feuille rend : un appareil à piloter, et si le média vient d'y
/// être envoyé.
class SendToDeviceResult {
  const SendToDeviceResult(this.device, {required this.sent});

  final RemoteDevice device;
  final bool sent;
}

/// « Envoyer sur un appareil » : les autres appareils du compte, ceux où Onyx
/// est ouvert d'abord. Toucher l'un d'eux y lance [mediaId], à [position] s'il
/// est donné, sinon là où en est le compte.
Future<SendToDeviceResult?> showSendToDeviceSheet(
  BuildContext context, {
  required ApiClient api,
  required int mediaId,
  Duration Function()? position,
  BuildContext? anchor,
}) {
  return showAdaptivePanel<SendToDeviceResult>(
    context,
    anchor: anchor,
    // Sans bouton où se poser (le lecteur), le panneau se centre : collé au
    // contexte d'un écran entier, il n'aurait aucune place.
    centered: anchor == null,
    width: 420,
    estimatedHeight: 420,
    sheetColor: AppColors.surfaceElevated,
    dragHandle: true,
    builder: (_) => SendToDeviceSheet(
      api: api,
      mediaId: mediaId,
      position: position,
    ),
  );
}

class SendToDeviceSheet extends StatefulWidget {
  const SendToDeviceSheet({
    super.key,
    required this.api,
    required this.mediaId,
    this.position,
  });

  final ApiClient api;
  final int mediaId;
  final Duration Function()? position;

  @override
  State<SendToDeviceSheet> createState() => _SendToDeviceSheetState();
}

class _SendToDeviceSheetState extends State<SendToDeviceSheet>
    with OnScreenState<SendToDeviceSheet> {
  /// Un appareil qu'on vient d'allumer apparaît sans rouvrir la feuille.
  static const Duration _refreshEvery = Duration(seconds: 4);

  List<RemoteDevice>? _devices;
  String? _error;
  String? _sendError;
  int? _sendingTo;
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
      final devices = await widget.api.listRemoteDevices();
      if (mounted) {
        setState(() {
          _devices = devices;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('SendToDevice: list: $e');
      if (!mounted) return;
      final outdated = e is DioException && e.response?.statusCode == 404;
      // Une relecture manquée garde la liste déjà là.
      if (_devices == null) {
        setState(() => _error = outdated
            ? tr('Mettez à jour le serveur Onyx pour envoyer sur un appareil.')
            : tr('Impossible de chercher vos appareils.'));
      }
    } finally {
      _loading = false;
    }
  }

  Future<void> _send(RemoteDevice device) async {
    if (_sendingTo != null) return;
    setState(() {
      _sendingTo = device.id;
      _sendError = null;
    });
    try {
      await widget.api.sendRemoteCommand(
        device.id,
        action: RemoteAction.play,
        mediaId: widget.mediaId,
        position: widget.position?.call() ?? Duration.zero,
      );
      if (mounted) {
        Navigator.of(context).pop(SendToDeviceResult(device, sent: true));
      }
    } catch (e) {
      debugPrint('SendToDevice: send: $e');
      if (!mounted) return;
      final gone = e is DioException && e.response?.statusCode == 409;
      setState(() {
        _sendingTo = null;
        _sendError = gone
            ? tr('Onyx n’est plus ouvert sur {0}.', [remoteDeviceName(device)])
            : tr('L’envoi n’a pas abouti. Réessayez.');
      });
      unawaited(_load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final panel = AdaptivePanelScope.isPanel(context);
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
              padding: EdgeInsets.fromLTRB(20, panel ? 18 : 0, 20, 12),
              child: Text(
                tr('Envoyer sur un appareil'),
                style: const TextStyle(
                    fontSize: AppType.title3, fontWeight: FontWeight.w700),
              ),
            ),
            if (_sendError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_sendError!,
                      style: const TextStyle(color: AppColors.textSecondary)),
                ),
              ),
            // Les rangées peignent leur encre sur ce calque, pas sous le fond
            // de la feuille ou du panneau.
            Flexible(
              child: Material(type: MaterialType.transparency, child: _body()),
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
          tr('Aucun autre appareil. Ouvrez Onyx sur votre télé ou votre '
              'ordinateur, avec ce compte.'),
          style: const TextStyle(color: AppColors.textSecondary, height: 1.45),
        ),
      );
    }
    // Douze appareils au plus : rien à construire paresseusement.
    return SingleChildScrollView(
      child: Column(children: [for (final device in devices) _row(device)]),
    );
  }

  Widget _row(RemoteDevice device) {
    final playing = device.playing;
    final status = !device.reachable
        ? tr('Ouvrez Onyx sur cet appareil')
        : playing != null
            ? tr('En lecture : {0}', [remotePlayingTitle(playing)])
            : tr('Prêt');
    return ListTile(
      enabled: device.reachable,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(remoteDeviceIcon(device)),
      title: Text(remoteDeviceName(device),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: _sendingTo == device.id
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : playing != null
              ? IconButton(
                  tooltip:
                      tr('Télécommande de {0}', [remoteDeviceName(device)]),
                  icon: const Icon(AppIcons.devices),
                  onPressed: () => Navigator.of(context)
                      .pop(SendToDeviceResult(device, sent: false)),
                )
              : null,
      onTap: device.reachable ? () => unawaited(_send(device)) : null,
    );
  }
}
