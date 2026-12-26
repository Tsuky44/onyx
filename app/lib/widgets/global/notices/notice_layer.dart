import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../services/notices/notice.dart';
import '../../../services/notices/notices.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../tv/tv_mode.dart';
import '../app_network_image.dart';
import 'notice_bell.dart';
import 'notice_bubble.dart';
import 'notice_style.dart';

/// La couche des messages, posée au-dessus de toutes les routes (`main.dart`).
///
/// Elle ne prend que la surface de ce qu'elle montre : la page dessous reste
/// utilisable. Tant qu'un lecteur est ouvert, elle ne dessine rien (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
class NoticeLayer extends StatefulWidget {
  const NoticeLayer({super.key, this.center});

  /// Pour les tests ; [NoticeCenter.instance] sinon.
  final NoticeCenter? center;

  @override
  State<NoticeLayer> createState() => _NoticeLayerState();
}

class _NoticeLayerState extends State<NoticeLayer> {
  NoticeCenter get _center => widget.center ?? NoticeCenter.instance;

  @override
  void initState() {
    super.initState();
    _center.addListener(_changed);
  }

  @override
  void didUpdateWidget(NoticeLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.center ?? NoticeCenter.instance;
    if (previous != _center) {
      previous.removeListener(_changed);
      _center.addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _center.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final center = _center;
    if (center.suspended) return const SizedBox.shrink();
    final confirmation = center.confirmation;
    final flight = center.flight;
    return Stack(
      children: [
        if (confirmation != null)
          NoticeBubble(
            key: ValueKey('bubble-${confirmation.id}'),
            confirmation: confirmation,
            onDone: () => center.confirmationDone(confirmation.id),
          ),
        if (flight != null)
          _FlightCard(
            key: ValueKey('flight-${flight.id}'),
            flight: flight,
            onLanded: () => center.flightLanded(flight.id),
          ),
      ],
    );
  }
}

/// Une annonce : elle tombe sous la cloche, se laisse lire, puis s'y
/// engouffre. Sans cloche à l'écran, elle s'efface en haut à droite.
class _FlightCard extends StatefulWidget {
  const _FlightCard({
    super.key,
    required this.flight,
    required this.onLanded,
  });

  final NoticeFlight flight;
  final VoidCallback onLanded;

  static const double width = 340;
  static const Duration life = Duration(seconds: 4);

  @override
  State<_FlightCard> createState() => _FlightCardState();
}

class _FlightCardState extends State<_FlightCard>
    with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(vsync: this);
  late final AnimationController _life = AnimationController(
    vsync: this,
    duration: _FlightCard.life,
  );
  late final AnimationController _fly = AnimationController(vsync: this);
  bool _hovered = false;
  bool _started = false;

  /// La cloche au moment du départ : l'en-tête ne bouge pas pendant le vol.
  Rect? _bell;

  Notice get _notice => widget.flight.notice;

  @override
  void initState() {
    super.initState();
    _life.addStatusListener((status) {
      if (status == AnimationStatus.completed) _takeOff();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enter.duration = AppMotion.fade(context, AppMotion.reveal);
    _fly.duration = AppMotion.fade(context, AppMotion.flip);
    if (_started) return;
    _started = true;
    _bell = NoticeBell.visibleRect();
    _enter.forward().whenComplete(() {
      if (mounted && !_hovered) _life.forward();
    });
  }

  void _hover(bool inside) {
    _hovered = inside;
    if (!_enter.isCompleted || _fly.isAnimating || _fly.isCompleted) return;
    if (inside) {
      _life.stop();
    } else {
      _life.forward();
    }
  }

  void _takeOff() {
    if (!mounted || _fly.isAnimating || _fly.isCompleted) return;
    _bell = NoticeBell.visibleRect() ?? _bell;
    _fly.forward().whenComplete(() {
      if (mounted) widget.onLanded();
    });
  }

  void _act() {
    _notice.onAction?.call();
    _life.stop();
    _takeOff();
  }

  @override
  void dispose() {
    _enter.dispose();
    _life.dispose();
    _fly.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = NoticeStyle.scaleOf(context);
    final media = MediaQuery.of(context);
    final screen = media.size;
    final width = math.min(_FlightCard.width * k, screen.width - 24);
    final bell = _bell;
    final double right;
    final double top;
    if (bell != null) {
      right = math.max(12.0, screen.width - bell.right);
      top = bell.bottom + 10 * k;
    } else {
      right = 16;
      top = media.padding.top + 16;
    }
    final withAction = _notice.hasAction && !TvScope.of(context);
    final reduced = AppMotion.reduced(context);
    final detail = _notice.detail;

    final card = Material(
      type: MaterialType.transparency,
      child: Container(
        width: width,
        padding: EdgeInsets.fromLTRB(12 * k, 10 * k, 10 * k, 10 * k),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(22 * k),
          border: Border.all(color: AppColors.border),
          boxShadow: NoticeStyle.shadow(k),
        ),
        child: Row(
          children: [
            if (_notice.imageUrl case final url?)
              ClipRRect(
                borderRadius: BorderRadius.circular(8 * k),
                child: AppNetworkImage(
                    url: url, width: 40 * k, height: 58 * k),
              )
            else
              NoticeToneBadge(tone: _notice.tone, size: 34 * k),
            SizedBox(width: 12 * k),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _notice.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NoticeStyle.message(k),
                  ),
                  if (detail != null)
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoticeStyle.detail(k),
                    ),
                ],
              ),
            ),
            if (withAction) ...[
              SizedBox(width: 10 * k),
              NoticeActionButton(
                label: _notice.actionLabel!,
                onPressed: _act,
                scale: k,
              ),
            ],
          ],
        ),
      ),
    );

    return Positioned(
      top: top,
      right: right,
      child: MouseRegion(
        onEnter: (_) => _hover(true),
        onExit: (_) => _hover(false),
        child: Semantics(
          container: true,
          liveRegion: true,
          label: _notice.message,
          child: AnimatedBuilder(
            animation: Listenable.merge([_enter, _fly]),
            child: card,
            builder: (context, child) {
              final enter = AppMotion.curve.transform(_enter.value);
              final fly = Curves.easeInCubic.transform(_fly.value);
              var offset = Offset(0, reduced ? 0 : -14 * k * (1 - enter));
              var scale = 1.0;
              var opacity = enter;
              if (_fly.value > 0) {
                if (bell != null && !reduced) {
                  // Du centre de la carte au centre de la cloche, en
                  // rétrécissant jusqu'à n'être plus qu'un point.
                  final from = Offset(
                      screen.width - right - width / 2, top + 30 * k);
                  offset = (bell.center - from) * fly;
                  scale = 1 - 0.94 * fly;
                  opacity = 1 - math.max(0.0, (fly - 0.6) / 0.4);
                } else {
                  opacity = 1 - _fly.value;
                }
              }
              return Opacity(
                opacity: opacity.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: offset,
                  child: Transform.scale(scale: scale, child: child),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
