import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_focus.dart';
import '../../../tv/tv_mode.dart';
import '../widgets/settings_ui.dart' show relativeTime;
import 'account_controller.dart';
import 'device_kind.dart';
import 'timeline_layout.dart';

/// La frise des appareils : chacun à sa dernière activité. Toucher un appareil
/// ou le nom d'une tranche le choisit, glisser choisit une période.
///
/// À la télécommande, on vise les tranches : cinquante pastilles seraient
/// cinquante arrêts avant la liste, qui les reprend toutes.
class DeviceTimeline extends StatefulWidget {
  const DeviceTimeline({
    super.key,
    required this.controller,
    required this.height,
    required this.dot,
    this.compact = false,
  });

  final AccountController controller;
  final double height;
  final double dot;
  final bool compact;

  @override
  State<DeviceTimeline> createState() => _DeviceTimelineState();
}

class _DeviceTimelineState extends State<DeviceTimeline>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(vsync: this);

  /// La période qu'on est en train de tracer.
  double? _from, _to;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entrance.value > 0 || _entrance.isAnimating) return;
    _entrance.duration = AppMotion.move(context, AppMotion.chartEntrance);
    if (_entrance.duration == Duration.zero) {
      _entrance.value = 1;
    } else {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  void _endDrag(TimelineLayout layout) {
    final from = _from, to = _to;
    setState(() => _from = _to = null);
    if (from == null || to == null) return;
    widget.controller
        .select(layout.between(math.min(from, to), math.max(from, to)));
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final tv = TvScope.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final layout = TimelineLayout.of(
        controller.shown,
        width: constraints.maxWidth,
        height: widget.height,
        dot: widget.dot,
        now: DateTime.now(),
        compact: widget.compact,
      );
      final from = _from, to = _to;
      final strip = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: widget.height,
          child: Stack(children: [
            for (final band in layout.bands)
              Positioned(
                left: band.left,
                width: band.width,
                top: 0,
                bottom: 0,
                child: AnimatedContainer(
                  duration: AppMotion.fade(context),
                  color: controller.allSelected(band.devices)
                      ? AppColors.primary.withValues(alpha: 0.14)
                      : Colors.white.withValues(
                          alpha: band.band.index.isOdd ? 0.022 : 0.045),
                ),
              ),
            for (final (i, dot) in layout.dots.indexed)
              AnimatedPositioned(
                key: ValueKey(dot.device.id),
                duration: AppMotion.move(context, AppMotion.emphasis),
                curve: AppMotion.curve,
                left: dot.center - layout.dotSize / 2,
                bottom: dot.bottom,
                width: layout.dotSize,
                height: layout.dotSize,
                child: ScaleTransition(
                  scale: CurvedAnimation(
                    parent: _entrance,
                    curve: Interval(
                      .6 * i / layout.dots.length,
                      .6 * i / layout.dots.length + .4,
                      curve: Curves.easeOutCubic,
                    ),
                  ),
                  child: _Dot(controller: controller, device: dot.device),
                ),
              ),
            if (from != null && to != null)
              Positioned(
                left: math.min(from, to),
                width: (to - from).abs(),
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.2),
                      border: Border.all(color: AppColors.primary),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
      double inside(double x) => x.clamp(0.0, constraints.maxWidth);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            for (final band in layout.bands)
              SizedBox(
                width: band.width,
                child: _BandLabel(
                  controller: controller,
                  band: band,
                  short: widget.compact,
                ),
              ),
          ]),
          const SizedBox(height: 4),
          if (tv)
            ExcludeFocus(child: strip)
          else
            MouseRegion(
              cursor: SystemMouseCursors.precise,
              child: GestureDetector(
                // Horizontal seulement : au doigt, un geste vertical continue
                // de faire défiler la page.
                onHorizontalDragStart: (details) => setState(
                    () => _from = _to = inside(details.localPosition.dx)),
                onHorizontalDragUpdate: (details) =>
                    setState(() => _to = inside(details.localPosition.dx)),
                onHorizontalDragEnd: (_) => _endDrag(layout),
                onHorizontalDragCancel: () =>
                    setState(() => _from = _to = null),
                child: strip,
              ),
            ),
        ],
      );
    });
  }
}

String _bandName(TimelineBand band, {required bool short}) => switch (band) {
      TimelineBand.now => short ? tr('Ici') : tr('Maintenant'),
      TimelineBand.today => short ? tr('Jour') : tr('Aujourd’hui'),
      TimelineBand.week => short ? tr('{0} j', [7]) : tr('7 jours'),
      TimelineBand.month => short ? tr('{0} j', [30]) : tr('30 jours'),
      TimelineBand.older => short ? tr('{0} j', [90]) : tr('90 jours'),
    };

class _BandLabel extends StatelessWidget {
  const _BandLabel({
    required this.controller,
    required this.band,
    required this.short,
  });

  final AccountController controller;
  final BandSlot band;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final count = band.devices.length;
    final enabled = band.devices.any((device) => !device.isCurrent);
    void choose() => controller.toggle(band.devices);
    return Semantics(
      button: enabled,
      selected: controller.allSelected(band.devices),
      label: '${_bandName(band.band, short: false)}, '
          '${trPlural(count, '{0} appareil', '{0} appareils')}',
      excludeSemantics: true,
      onTap: enabled ? choose : null,
      child: TvFocusable(
        enabled: enabled,
        onSelect: choose,
        focusScale: 1,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: enabled ? choose : null,
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 28,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text.rich(
                  TextSpan(
                    text: '${_bandName(band.band, short: short)} ',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppType.footnote,
                      fontWeight: FontWeight.w600,
                    ),
                    children: [
                      TextSpan(
                        text: '$count',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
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
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.controller, required this.device});

  final AccountController controller;
  final ConnectedDevice device;

  @override
  Widget build(BuildContext context) {
    final kind = DeviceKind.of(device.client);
    final selected = controller.isSelected(device);
    final hovered = controller.hovered == device.id;
    final (fill, ink) = device.isCurrent
        ? (AppColors.success, AppColors.onSuccess)
        : selected
            ? (AppColors.textPrimary, AppColors.background)
            : (
                Color.lerp(AppColors.surface, kind.color, hovered ? .5 : .26)!,
                Color.lerp(kind.color, Colors.white, .38)!,
              );
    final when =
        device.isCurrent ? tr('Cet appareil') : relativeTime(device.lastSeenAt);
    return Tooltip(
      message: '${device.displayName}\n'
          '${[if (device.client.isNotEmpty) device.client, when].join(' · ')}',
      child: MouseRegion(
        onEnter: (_) => controller.hover(device),
        onExit: (_) => controller.unhover(device),
        // La liste dessous dit la même chose, ligne par ligne, au lecteur
        // d'écran.
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: device.isCurrent ? null : () => controller.toggle([device]),
            child: AnimatedContainer(
              duration: AppMotion.fade(context, AppMotion.micro),
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
              child: FittedBox(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Icon(kind.icon, color: ink, size: 26),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
