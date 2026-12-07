import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/remote_playback.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_type.dart';
import '../../utils/poster_url.dart';
import 'account_menu_route.dart';
import 'app_network_image.dart';
import 'remote_playback_notice.dart';
import 'remote_playback_slot.dart';

/// « Sur Salon » dans la barre du haut d'un ordinateur : la notification
/// « En lecture sur un autre appareil », rangée (ADR 2026-12-05).
///
/// Elle n'existe que tant que la notification de l'accueil s'y est rangée
/// ([RemotePlaybackSlot.docked]) : au premier défilement de l'accueil, ou
/// au bout de [RemotePlaybackBanner.dockDelay]. Un clic rouvre sous elle la
/// même carte que l'accueil montrait, d'où l'on reprend ou l'écarte.
class RemotePlaybackDockButton extends StatelessWidget {
  const RemotePlaybackDockButton({super.key});

  /// La hauteur de la pastille : celle des disques de la barre, pour que la
  /// rangée reste d'une seule hauteur.
  static const double height = 34;

  /// Le nom de l'appareil n'allonge pas la barre au-delà.
  static const double maxLabelWidth = 140;

  @override
  Widget build(BuildContext context) {
    final slot = RemotePlaybackSlotScope.maybeOf(context);
    final play = slot?.play;
    final shown = slot != null && play != null && slot.docked;
    // Elle s'ouvre depuis la droite, là où la carte vient de disparaître.
    return AnimatedSwitcher(
      duration: AppMotion.move(context, AppMotion.emphasis),
      switchInCurve: AppMotion.curve,
      switchOutCurve: AppMotion.curve,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SizeTransition(
          sizeFactor: animation,
          axis: Axis.horizontal,
          alignment: AlignmentDirectional.centerEnd,
          child: child,
        ),
      ),
      child: shown
          ? _Pill(
              key: ValueKey(play.session.sessionId),
              slot: slot,
              play: play,
            )
          : const SizedBox.shrink(),
    );
  }
}

enum _Pick { resume, dismiss }

/// La pastille elle-même. Chacune a sa clé d'ancrage : pendant que l'une
/// s'efface et qu'une autre arrive, elles ne la partagent pas.
class _Pill extends StatefulWidget {
  const _Pill({super.key, required this.slot, required this.play});

  final RemotePlaybackSlot slot;
  final RemotePlayback play;

  @override
  State<_Pill> createState() => _PillState();
}

class _PillState extends State<_Pill> {
  static const double _thumb = 24;
  static const double _dot = 8;

  final GlobalKey _anchorKey = GlobalKey();
  bool _hovered = false;

  String? _posterUrl() {
    final baseUrl =
        Provider.of<AuthProvider>(context, listen: false).apiClient.baseUrl;
    return cardPosterUrl(widget.play.session.posterUrl, serverBaseUrl: baseUrl);
  }

  Future<void> _open() async {
    final slot = widget.slot;
    final poster = _posterUrl();
    final pick = await showAnchoredPanel<_Pick>(
      context: context,
      anchorKey: _anchorKey,
      panel: (_, pick) => RemotePlaybackNotice(
        play: widget.play,
        posterUrl: poster,
        onResume: () => pick(_Pick.resume),
        onDismiss: () => pick(_Pick.dismiss),
      ),
    );
    // Lus après la fermeture : la lecture a pu s'arrêter là-bas pendant que
    // la carte était ouverte, et la place est alors vide.
    switch (pick) {
      case _Pick.resume:
        slot.onResume?.call();
      case _Pick.dismiss:
        slot.onDismiss?.call();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.play.session;
    final device =
        s.deviceName.isNotEmpty ? s.deviceName : tr('un autre appareil');
    final poster = _posterUrl();
    const radius =
        BorderRadius.all(Radius.circular(RemotePlaybackDockButton.height / 2));

    final thumb = Stack(
      clipBehavior: Clip.none,
      children: [
        ClipOval(
          child: SizedBox.square(
            dimension: _thumb,
            child: poster == null
                ? const ColoredBox(
                    color: AppColors.surfaceHover,
                    child: Icon(AppIcons.play,
                        size: 13, color: AppColors.textPrimary),
                  )
                : AppNetworkImage(
                    url: poster,
                    width: _thumb,
                    height: _thumb,
                    errorWidget:
                        const ColoredBox(color: AppColors.surfaceHover),
                  ),
          ),
        ),
        // « En direct » : la lecture continue là-bas pendant qu'on regarde.
        Positioned(
          right: -1,
          top: -1,
          child: Container(
            width: _dot,
            height: _dot,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.success,
              border: Border.all(color: AppColors.background, width: 1.5),
            ),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: tr('En lecture sur {0}', [device]),
        child: Semantics(
          button: true,
          label: tr(
              'En lecture sur {0} : {1}. Reprendre ici.', [device, s.headline]),
          excludeSemantics: true,
          child: Material(
            key: _anchorKey,
            color: Colors.transparent,
            child: InkWell(
              onTap: _open,
              onHover: (hovered) => setState(() => _hovered = hovered),
              customBorder: const StadiumBorder(),
              child: AnimatedContainer(
                duration: AppMotion.fade(context, AppMotion.micro),
                curve: AppMotion.curve,
                height: RemotePlaybackDockButton.height,
                padding: const EdgeInsets.fromLTRB(5, 0, 12, 0),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  // Le verre des disques de la barre (`GlassIconButton`).
                  color: Colors.white.withValues(alpha: _hovered ? 0.14 : 0.08),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    thumb,
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                          maxWidth: RemotePlaybackDockButton.maxLabelWidth),
                      child: Text(
                        tr('Sur {0}', [device]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: AppType.subhead,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
