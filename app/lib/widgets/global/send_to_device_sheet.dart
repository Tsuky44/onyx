import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../services/api_client.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../utils/format.dart';
import '../../utils/screen_time_refusal.dart';
import 'adaptive_panel.dart';
import 'child_title_offer.dart';
import 'device_picker.dart';
import 'remote_device_info.dart';
import 'remote_tv_picker.dart';

/// Ce que la feuille rend : un appareil à piloter, et si le média vient d'y
/// être envoyé.
class SendToDeviceResult {
  const SendToDeviceResult(this.device, {required this.sent});

  final RemoteDevice device;
  final bool sent;
}

/// « Lire sur… » : les autres appareils du compte et ceux de ses enfants, ceux où
/// Onyx est ouvert d'abord. Toucher l'un d'eux y lance [mediaId].
///
/// Depuis le lecteur, [position] donne la seconde où il en est : la feuille
/// devient « Continuer sur… ». Depuis une fiche, le média part là où en est
/// le compte, ou du début si on le choisit ([resumeAt] dit où il en est ;
/// sans progression, pas de choix).
Future<SendToDeviceResult?> showSendToDeviceSheet(
  BuildContext context, {
  required ApiClient api,
  required int mediaId,
  Duration Function()? position,
  String? title,
  Duration? resumeAt,
  BuildContext? anchor,
}) {
  return showAdaptivePanel<SendToDeviceResult>(
    context,
    anchor: anchor,
    // Sans bouton où se poser (le lecteur), le panneau se centre : collé au
    // contexte d'un écran entier, il n'aurait aucune place.
    centered: anchor == null,
    width: 420,
    estimatedHeight: 480,
    sheetColor: AppColors.surfaceElevated,
    dragHandle: true,
    builder: (_) => SendToDeviceSheet(
      api: api,
      mediaId: mediaId,
      position: position,
      title: title,
      resumeAt: resumeAt,
    ),
  );
}

/// La question avant de lancer sur un appareil occupé.
DevicePickerConfirm? sendToDeviceConfirm(RemoteDevice device) {
  if (device.otherProfile) {
    return (
      question: tr('Quelqu’un d’autre utilise cet appareil. Y lancer quand '
          'même ?'),
      action: tr('Lancer'),
    );
  }
  if (device.playing != null) {
    return (
      question: tr('Remplacer la lecture en cours sur cet appareil ?'),
      action: tr('Remplacer'),
    );
  }
  return null;
}

class SendToDeviceSheet extends StatefulWidget {
  const SendToDeviceSheet({
    super.key,
    required this.api,
    required this.mediaId,
    this.position,
    this.title,
    this.resumeAt,
  });

  final ApiClient api;
  final int mediaId;
  final Duration Function()? position;
  final String? title;
  final Duration? resumeAt;

  @override
  State<SendToDeviceSheet> createState() => _SendToDeviceSheetState();
}

class _SendToDeviceSheetState extends State<SendToDeviceSheet> {
  bool _fromStart = false;

  /// Le lecteur, à l'ouverture : la seconde qu'annonce le sous-titre.
  late final Duration? _playerAt = widget.position?.call();

  bool get _offersChoice =>
      widget.position == null &&
      (widget.resumeAt ?? Duration.zero) > Duration.zero;

  Future<String?> _send(RemoteDevice device) async {
    final fromStart = _offersChoice && _fromStart;
    try {
      await widget.api.sendRemoteCommand(
        device.id,
        action: RemoteAction.play,
        mediaId: widget.mediaId,
        position: fromStart
            ? Duration.zero
            : widget.position?.call() ?? Duration.zero,
        fromStart: fromStart,
      );
      if (mounted) {
        Navigator.of(context).pop(SendToDeviceResult(device, sent: true));
      }
      return null;
    } catch (e) {
      debugPrint('SendToDevice: send: $e');
      final status = e is DioException ? e.response?.statusCode : null;
      if (device.child case final child? when status == 403) {
        if (!mounted) return null;
        final added = await offerTitleToChild(context,
            api: widget.api, child: child, mediaId: widget.mediaId);
        return added && mounted ? _send(device) : null;
      }
      return screenTimeRefusal(e, child: device.child) ??
          (status == 409
              ? tr(
                  'Onyx n’est plus ouvert sur {0}.', [remoteDeviceName(device)])
              : tr('L’envoi n’a pas abouti. Réessayez.'));
    }
  }

  /// « Reprendre à 32:10 » est la place du compte, pas celle de l'enfant : sa
  /// ligne dit ce qui va vraiment se passer.
  String _statusOf(RemoteDevice device) {
    final child = device.child;
    final idle = device.playing == null && !device.otherProfile;
    if (child != null && idle && _offersChoice && !_fromStart) {
      return tr('Reprend où en est {0}', [child.username]);
    }
    return remoteTargetStatus(device, connected: false);
  }

  @override
  Widget build(BuildContext context) {
    final playerAt = _playerAt;
    return DevicePicker(
      api: widget.api,
      title: playerAt != null ? tr('Continuer sur…') : tr('Lire sur…'),
      subtitle: playerAt != null
          ? tr('Reprend à {0} sur l’appareil choisi.',
              [formatPlaybackTime(playerAt.inSeconds)])
          : widget.title,
      header: _offersChoice ? _startChoice() : null,
      here: playerAt != null
          ? DevicePickerHere(status: tr('En lecture ici'))
          : null,
      statusOf: _statusOf,
      confirmOf: sendToDeviceConfirm,
      trailingOf: (d) => d.playing == null
          ? null
          : IconButton(
              tooltip: tr('Télécommande de {0}', [remoteDeviceName(d)]),
              icon: const Icon(AppIcons.devices),
              onPressed: () =>
                  Navigator.of(context).pop(SendToDeviceResult(d, sent: false)),
            ),
      onPick: _send,
      outdatedMessage:
          tr('Mettez à jour le serveur Onyx pour envoyer sur un appareil.'),
      offlineHint: tr('Ouvrez Onyx dessus pour y lire'),
    );
  }

  Widget _startChoice() {
    final at = formatPlaybackTime(widget.resumeAt!.inSeconds);
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: false, label: Text(tr('Reprendre à {0}', [at]))),
        ButtonSegment(value: true, label: Text(tr('Depuis le début'))),
      ],
      selected: {_fromStart},
      onSelectionChanged: (choice) => setState(() => _fromStart = choice.first),
    );
  }
}
