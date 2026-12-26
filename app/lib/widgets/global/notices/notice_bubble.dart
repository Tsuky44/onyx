import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../services/notices/notice.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../tv/tv_mode.dart';
import 'notice_floor.dart';
import 'notice_style.dart';

/// La réponse à un geste : une capsule charbon, toujours à la même place, en
/// bas au centre (ADR 2026-12-25-fytroz-les-reponses-ont-une-place-fixe).
///
/// Elle naît en disque blanc, monte de quelques points et s'étire en capsule ;
/// la marée d'accent se retire pendant sa vie, puis elle se replie. Un appui
/// ou un glissement vers le bas la replie avant l'heure.
class NoticeBubble extends StatefulWidget {
  const NoticeBubble({
    super.key,
    required this.confirmation,
    required this.onDone,
  });

  final NoticeConfirmation confirmation;

  /// La bulle a fini de se replier.
  final VoidCallback onDone;

  static const double height = 48;
  static const double maxWidth = 440;

  /// La marge des côtés : celle de la barre d'onglets d'un téléphone.
  static const double margin = 16;

  @override
  State<NoticeBubble> createState() => _NoticeBubbleState();
}

class _NoticeBubbleState extends State<NoticeBubble>
    with TickerProviderStateMixin {
  late final AnimationController _shape = AnimationController(vsync: this);
  late final AnimationController _life = AnimationController(
    vsync: this,
    duration: widget.confirmation.duration,
  );
  bool _leaving = false;
  bool _hovered = false;

  Notice get _notice => widget.confirmation.notice;

  @override
  void initState() {
    super.initState();
    _life.addStatusListener((status) {
      if (status == AnimationStatus.completed) _leave();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shape.duration = AppMotion.fade(context, AppMotion.reveal);
    if (_shape.isDismissed && !_leaving) {
      _shape.forward().whenComplete(() {
        if (mounted && !_leaving && !_hovered) _life.forward();
      });
    }
  }

  void _leave() {
    if (_leaving || !mounted) return;
    _leaving = true;
    _life.stop();
    _shape.reverse().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  void _hover(bool inside) {
    _hovered = inside;
    if (_leaving || !_shape.isCompleted) return;
    if (inside) {
      _life.stop();
    } else {
      _life.forward();
    }
  }

  void _act() {
    final action = _notice.onAction;
    _leave();
    action?.call();
  }

  @override
  void dispose() {
    _shape.dispose();
    _life.dispose();
    super.dispose();
  }

  /// La taille de la capsule ouverte : son icône, son texte, son bouton. Un
  /// message trop long pour une ligne en prend deux plutôt que d'être coupé.
  Size _sizeFor(double k, double screen, bool withAction) {
    // Les marges de [_Content] : 9 à gauche, l'icône de 30, 10 d'écart ; puis
    // 18 à droite, ou 10, le bouton (son texte et 2 × 14) et 6. Et deux points
    // de plus : un arrondi de mesure ne doit pas couper le dernier mot.
    final end = withAction
        ? 44 * k + _measure(_notice.actionLabel, NoticeStyle.action(k)).width
        : 18 * k;
    final around = 49 * k + end + 2;
    final room = math.max(
        0.0,
        math.min(NoticeBubble.maxWidth * k, screen - 2 * NoticeBubble.margin) -
            around);
    final message = _measure(_notice.message, NoticeStyle.message(k),
        maxLines: 2, maxWidth: room);
    final detail =
        _measure(_notice.detail, NoticeStyle.detail(k), maxWidth: room);
    return Size(
      around + math.max(message.width, detail.width),
      math.max(
          NoticeBubble.height * k, message.height + detail.height + 26 * k),
    );
  }

  Size _measure(
    String? text,
    TextStyle style, {
    int maxLines = 1,
    double maxWidth = double.infinity,
  }) {
    if (text == null || text.isEmpty) return Size.zero;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      ellipsis: '…',
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    final size = painter.size;
    painter.dispose();
    return size;
  }

  @override
  Widget build(BuildContext context) {
    final k = NoticeStyle.scaleOf(context);
    // Une télécommande n'atteint pas ce qui est posé au-dessus des pages
    // (ADR de la pilule, §7) : sur un téléviseur, la bulle parle sans bouton.
    final withAction = _notice.hasAction && !TvScope.of(context);
    final size = _sizeFor(k, MediaQuery.sizeOf(context).width, withAction);
    final target = NoticeFloor.placeFor(context, size, scale: k);
    final height = size.height;
    final start = Rect.fromCenter(
      center: target.center + Offset(0, 16 * k),
      width: height,
      height: height,
    );
    final reduced = AppMotion.reduced(context);

    return AnimatedBuilder(
      animation: Listenable.merge([_shape, _life]),
      builder: (context, _) {
        final t = AppMotion.curve.transform(_shape.value);
        // Sous « réduire les animations », la forme ne voyage pas : elle
        // apparaît et s'efface en place.
        final rect = reduced ? target : Rect.lerp(start, target, t)!;
        final radius = rect.shortestSide / 2;
        final fill = Color.lerp(
            AppColors.textPrimary, AppColors.surfaceElevated, reduced ? 1 : t)!;
        final opacity = (_shape.value / 0.35).clamp(0.0, 1.0);
        final content = ((_shape.value - 0.55) / 0.45).clamp(0.0, 1.0);
        return Positioned.fromRect(
          rect: rect,
          child: Opacity(
            opacity: opacity,
            child: MouseRegion(
              onEnter: (_) => _hover(true),
              onExit: (_) => _hover(false),
              child: GestureDetector(
                onTap: _leave,
                onVerticalDragEnd: (drag) {
                  if ((drag.primaryVelocity ?? 0) > 0) _leave();
                },
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: _notice.message,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(radius),
                      border: Border.all(
                        color: _notice.tone == NoticeTone.error
                            ? AppColors.error.withValues(alpha: 0.5)
                            : AppColors.border,
                      ),
                      boxShadow: NoticeStyle.shadow(k),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            painter: NoticeTidePainter(
                              level: _shape.isCompleted || _leaving
                                  ? 1 - _life.value
                                  : 1,
                              radius: radius,
                            ),
                          ),
                          OverflowBox(
                            minWidth: target.width,
                            maxWidth: target.width,
                            minHeight: target.height,
                            maxHeight: target.height,
                            child: Opacity(
                              opacity: content,
                              child: _Content(
                                notice: _notice,
                                scale: k,
                                withAction: withAction,
                                onAction: _act,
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
          ),
        );
      },
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({
    required this.notice,
    required this.scale,
    required this.withAction,
    required this.onAction,
  });

  final Notice notice;
  final double scale;
  final bool withAction;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final k = scale;
    final detail = notice.detail;
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: EdgeInsets.fromLTRB(9 * k, 0, withAction ? 6 * k : 18 * k, 0),
        child: Row(
          children: [
            NoticeToneBadge(tone: notice.tone, size: 30 * k),
            SizedBox(width: 10 * k),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    notice.message,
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
                label: notice.actionLabel!,
                onPressed: onAction,
                scale: k,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
