import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../providers/auth_provider.dart';
import '../../screens/cast/cast_remote_screen.dart';
import '../../services/cast/cast_playback.dart';
import '../../services/cast/cast_resume.dart';
import '../../services/cast/cast_support.dart';
import '../../services/remote_control_inbox.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import 'cast_sheet.dart';

/// Le bouton « Diffuser » d'une fiche : envoie le média à un Chromecast ou à
/// une Apple TV. Pendant une diffusion, il rouvre la télécommande.
///
/// Rien sur un téléviseur, sur le bureau, ni pour une vidéo de l'appareil
/// ([CastSupport.canCast]), ni sans compte (lien de partage), comme
/// « Lire sur un autre appareil ».
class CastButton extends StatefulWidget {
  const CastButton({super.key, required this.media, this.resumeAt});

  final CastMedia media;

  /// Où en est le compte : la diffusion reprend là.
  final Duration? resumeAt;

  @override
  State<CastButton> createState() => _CastButtonState();
}

class _CastButtonState extends State<CastButton> {
  bool get _offered =>
      RemoteControlInbox.instance != null &&
      CastSupport.canCast(widget.media.id);

  @override
  void initState() {
    super.initState();
    if (_offered) {
      unawaited(CastResume.tryOnce(context.read<AuthProvider>().apiClient));
    }
  }

  Future<void> _open(CastPlayback? running) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (running != null) {
      openCastRemote(navigator);
      return;
    }
    final started = await showCastSheet(
      context,
      api: context.read<AuthProvider>().apiClient,
      media: widget.media,
      startSeconds: () => widget.resumeAt?.inSeconds ?? 0,
      anchor: context,
    );
    if (started != null && navigator.mounted) openCastRemote(navigator);
  }

  @override
  Widget build(BuildContext context) {
    if (!_offered) return const SizedBox.shrink();
    return ValueListenableBuilder<CastPlayback?>(
      valueListenable: CastPlayback.current,
      builder: (context, running, _) => IconButton(
        tooltip: running != null
            ? tr('Diffusion en cours sur {0}', [running.receiver.deviceName])
            : tr('Diffuser sur un téléviseur'),
        icon: Icon(
          running != null ? AppIcons.castActive : AppIcons.cast,
          color: running != null ? AppColors.primary : null,
        ),
        onPressed: () => _open(running),
      ),
    );
  }
}
