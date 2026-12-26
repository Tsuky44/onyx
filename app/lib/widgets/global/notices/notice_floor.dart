import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../screens/shell/mobile_bottom_nav.dart';
import '../../../utils/responsive.dart';

/// Ce qui flotte déjà en bas de l'écran (la télécommande réduite, la pilule de
/// mise à jour, la barre de sélection d'une liste) : la réponse à un geste se
/// pose au-dessus, jamais dessus (ADR
/// 2026-12-25-fytroz-les-reponses-ont-une-place-fixe).
class NoticeFloor extends StatefulWidget {
  const NoticeFloor({super.key, required this.child});

  final Widget child;

  /// L'écart entre la bulle et ce qui est dessous.
  static const double gap = 12;

  /// La place d'une bulle de [size] : en bas au centre, au-dessus de la barre
  /// d'onglets d'un téléphone et du clavier, puis de chaque barre posée là.
  /// La même sur tous les écrans, quel que soit le bouton touché. [scale] :
  /// celui des messages (voir `NoticeStyle.scaleOf`).
  static Rect placeFor(BuildContext context, Size size, {double scale = 1}) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final base = AppLayout.isCompact(context)
        ? MobileBottomNav.bottomFor(media.padding) +
            MobileBottomNav.height +
            gap
        : 28 * scale + media.padding.bottom;
    var rect = Rect.fromLTWH(
      (screen.width - size.width) / 2,
      screen.height - media.viewInsets.bottom - base - size.height,
      size.width,
      size.height,
    );
    // De bas en haut : s'écarter de l'une peut en faire toucher une autre.
    final taken = _NoticeFloorState._visibleRects()
      ..sort((a, b) => b.bottom.compareTo(a.bottom));
    for (final other in taken) {
      if (other.inflate(gap - 1).overlaps(rect)) {
        rect = rect.translate(0, other.top - gap - rect.bottom);
      }
    }
    final top = media.padding.top + gap;
    return rect.translate(0, math.max(0, top - rect.top));
  }

  @override
  State<NoticeFloor> createState() => _NoticeFloorState();
}

class _NoticeFloorState extends State<NoticeFloor> {
  static final List<_NoticeFloorState> _mounted = [];

  /// Faux sous une page qui la recouvre : une barre qu'on ne voit pas ne
  /// déplace rien.
  bool _shown = true;

  static List<Rect> _visibleRects() => [
        for (final floor in _mounted)
          if (floor._rect case final rect?) rect,
      ];

  Rect? get _rect {
    if (!_shown) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    if (box.size.isEmpty) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  void initState() {
    super.initState();
    _mounted.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    _mounted.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
