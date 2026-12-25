import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_control.dart';
import '../../models/remote_state.dart';
import '../../screens/remote/tv_remote_screen.dart';
import '../../services/notices/notices.dart';
import '../../services/remote_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../utils/on_screen.dart';
import '../../utils/poster_url.dart';
import 'app_network_image.dart';
import 'glass_chrome.dart';
import 'notices/notice_floor.dart';
import 'remote_device_info.dart';

/// Le mini-lecteur de la télé pilotée (docs/telecommande-telephone.md, 5.4) :
/// affiche, titre, lecture/pause et une ligne de progression, en bas de la
/// coquille, sur les onglets comme sur les fiches. Un appui ou un glissement
/// vers le haut ouvre la télécommande.
///
/// Il vit dans la coquille et non au-dessus du navigateur racine : le
/// lecteur, la télécommande, les feuilles et les dialogues, tous poussés sur
/// la racine, le recouvrent d'eux-mêmes, et il n'a pas à deviner ce qui est
/// au premier plan.
class RemoteMiniPlayer extends StatefulWidget {
  const RemoteMiniPlayer({super.key, required this.session});

  final RemoteSession session;

  /// Sa hauteur, que la coquille réserve sous le contenu des pages.
  static const double height = 60;

  /// L'écart avec la barre d'onglets, ou le bas de l'écran.
  static const double gap = 8;

  /// La largeur hors téléphone, où il flotte dans le coin.
  static const double wideWidth = 380;

  /// Il se montre quand la télé lit (ou ouvre) un titre de ce compte.
  static bool showsFor(RemoteSession? session) {
    if (session == null || !session.isConnected || session.otherProfile) {
      return false;
    }
    final state = session.state;
    return state != null &&
        state.media != null &&
        state.playback != RemotePlayerPhase.idle;
  }

  @override
  State<RemoteMiniPlayer> createState() => _RemoteMiniPlayerState();
}

class _RemoteMiniPlayerState extends State<RemoteMiniPlayer>
    with OnScreenState<RemoteMiniPlayer> {
  /// La ligne de progression avance seule entre deux états publiés, tant
  /// qu'on la voit : sous le lecteur ou la télécommande, elle s'arrête.
  Timer? _tick;

  @override
  void didChangeOnScreen(bool onScreen) => _changed();

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(RemoteMiniPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.session, widget.session)) return;
    oldWidget.session.removeListener(_changed);
    widget.session.addListener(_changed);
  }

  @override
  void dispose() {
    _tick?.cancel();
    widget.session.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final playing = isOnScreen &&
        widget.session.state?.playback == RemotePlayerPhase.playing;
    if (playing && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!playing) {
      _tick?.cancel();
      _tick = null;
    }
    if (mounted) setState(() {});
  }

  void _open() => openTvRemote(Navigator.of(context, rootNavigator: true),
      session: widget.session);

  Future<void> _toggle(bool paused) async {
    unawaited(HapticFeedback.selectionClick());
    try {
      await widget.session
          .send(paused ? RemoteAction.resume : RemoteAction.pause);
    } on RemoteSessionException catch (e) {
      if (!mounted) return;
      Notices.confirm(e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final state = session.state;
    final media = state?.media;
    final device = session.device;
    if (state == null || media == null || device == null) {
      return const SizedBox.shrink();
    }
    final paused = state.playback == RemotePlayerPhase.paused;
    final busy = state.playback == RemotePlayerPhase.starting ||
        state.playback == RemotePlayerPhase.buffering;
    final total = state.duration.inMilliseconds;
    final progress = total <= 0
        ? 0.0
        : (session.position.inMilliseconds / total).clamp(0.0, 1.0);
    final name = remoteDeviceName(device);
    final detail = remoteMediaDetail(media);
    const radius = BorderRadius.all(Radius.circular(16));

    final card = GlassSurface(
      borderRadius: radius,
      dense: true,
      child: SizedBox(
        height: RemoteMiniPlayer.height,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 4, 9),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 31,
                      height: 44,
                      child: AppNetworkImage(
                        url: cardPosterUrl(media.posterUrl,
                            serverBaseUrl: session.api?.baseUrl),
                        errorWidget: const ColoredBox(
                          color: AppColors.surfaceElevated,
                          child: Icon(AppIcons.movie,
                              size: 16, color: AppColors.textMuted),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          remoteMediaHeadline(media),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: AppType.body),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(remoteDeviceIcon(device),
                                size: 13, color: AppColors.accent),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                detail == null
                                    ? name
                                    : tr('{0} · {1}', [name, detail]),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: AppType.footnote),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: paused ? tr('Lecture') : tr('Pause'),
                      onPressed: () => unawaited(_toggle(paused)),
                      icon: Icon(paused ? AppIcons.play : AppIcons.pause,
                          size: 24),
                    ),
                ],
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 0,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 2,
                  color: AppColors.textPrimary,
                  backgroundColor: Colors.white.withValues(alpha: 0.18),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return NoticeFloor(
      child: Semantics(
        container: true,
        label: tr('En lecture sur {0} : {1}. Ouvrir la télécommande.',
            [name, remoteMediaHeadline(media)]),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _open,
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -150) _open();
          },
          child: DecoratedBox(
            decoration: const BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: card,
          ),
        ),
      ),
    );
  }
}

/// Suit [RemoteMiniPlayer.showsFor] pour la coquille, qui réserve sa place :
/// elle ne se reconstruit que quand il apparaît ou s'en va, pas à chaque état
/// publié par la télé.
class RemoteMiniPlayerVisibility extends ValueNotifier<bool> {
  RemoteMiniPlayerVisibility(this.session)
      : super(RemoteMiniPlayer.showsFor(session)) {
    session?.addListener(_update);
  }

  final RemoteSession? session;

  void _update() => value = RemoteMiniPlayer.showsFor(session);

  @override
  void dispose() {
    session?.removeListener(_update);
    super.dispose();
  }
}
