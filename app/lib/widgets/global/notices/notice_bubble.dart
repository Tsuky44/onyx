import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../screens/shell/mobile_bottom_nav.dart';
import '../../../services/notices/notice.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/responsive.dart';
import 'notice_style.dart';

/// La réponse à un geste, née de ce qu'on vient de toucher (piste « Ancrée »,
/// ADR 2026-12-08-fytroz-notifications-ancrees-et-cloche).
///
/// Elle part du rectangle du bouton, blanche comme lui, et s'étire en une
/// capsule charbon centrée sur lui ; la marée d'accent se retire pendant sa
/// vie, puis la capsule se replie dans le bouton. Sans bouton connu, elle
/// monte du bas de l'écran.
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
  static const double heightWithDetail = 62;
  static const double maxWidth = 380;
  static const double margin = 12;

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

  /// La largeur de la capsule ouverte : son texte, son icône, son bouton.
  double _widthFor(double k, double screen, bool withAction) {
    final text = math.max(
      _measure(_notice.message, NoticeStyle.message(k)),
      _measure(_notice.detail, NoticeStyle.detail(k)),
    );
    // Les marges de [_Content] : 9 à gauche, l'icône de 30, 10 d'écart ; puis
    // 18 à droite, ou 10, le bouton (son texte et 2 × 14) et 6.
    final end = withAction
        ? 10 * k + _measure(_notice.actionLabel, NoticeStyle.action(k)) +
            28 * k +
            6 * k
        : 18 * k;
    // Quelques points de marge : un arrondi de mesure ne doit pas couper le
    // dernier mot.
    final width = 49 * k + text + end + 4 * k;
    return math.min(width,
        math.min(NoticeBubble.maxWidth * k, screen - 2 * NoticeBubble.margin));
  }

  double _measure(String? text, TextStyle style) {
    if (text == null || text.isEmpty) return 0;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final k = NoticeStyle.scaleOf(context);
    final media = MediaQuery.of(context);
    final screen = media.size;
    // Une télécommande n'atteint pas ce qui est posé au-dessus des pages
    // (ADR de la pilule, §7) : sur un téléviseur, la bulle parle sans bouton.
    final withAction = _notice.hasAction && !TvScope.of(context);
    final height = (_notice.detail == null
            ? NoticeBubble.height
            : NoticeBubble.heightWithDetail) *
        k;
    final width = _widthFor(k, screen.width, withAction);

    final anchor = widget.confirmation.anchor;
    final Offset center;
    final Rect start;
    if (anchor != null) {
      center = anchor.center;
      start = anchor;
    } else {
      final compact = AppLayout.isCompact(context);
      final bottom = compact
          ? MobileBottomNav.bottomFor(media.padding) +
              MobileBottomNav.height +
              12
          : 28 * k + media.padding.bottom;
      center = Offset(screen.width / 2, screen.height - bottom - height / 2);
      start = Rect.fromCenter(center: center, width: height, height: height);
    }
    final m = NoticeBubble.margin;
    final target = Rect.fromCenter(
      center: Offset(
        center.dx.clamp(
          m + width / 2,
          math.max(m + width / 2, screen.width - m - width / 2),
        ),
        center.dy.clamp(
          media.padding.top + m + height / 2,
          math.max(media.padding.top + m + height / 2,
              screen.height - media.padding.bottom - m - height / 2),
        ),
      ),
      width: width,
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
                    maxLines: 1,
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
