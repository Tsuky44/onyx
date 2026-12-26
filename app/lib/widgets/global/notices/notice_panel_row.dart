import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';

/// Une ligne qu'on touche, qu'on survole ou qu'on vise à la télécommande,
/// éclairée comme celles du menu du compte.
class NoticePanelRow extends StatefulWidget {
  const NoticePanelRow({
    super.key,
    required this.scale,
    required this.label,
    required this.onSelect,
    required this.child,
    this.first = false,
    this.compact = false,
  });

  final double scale;
  final String label;
  final VoidCallback onSelect;
  final Widget child;
  final bool first;
  final bool compact;

  @override
  State<NoticePanelRow> createState() => _NoticePanelRowState();
}

class _NoticePanelRowState extends State<NoticePanelRow> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.scale;
    final lit = _focused || _hovered;
    final radius = BorderRadius.circular(12 * s);
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: TvFocusable(
        autofocus: widget.first,
        entry: widget.first,
        focusScale: 1.0,
        showRing: false,
        borderRadius: radius,
        onSelect: widget.onSelect,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onSelect,
            child: AnimatedContainer(
              duration: AppMotion.fade(context, AppMotion.micro),
              curve: AppMotion.curve,
              // Une cible de 44 points au doigt, icône seule comprise.
              constraints: widget.compact
                  ? BoxConstraints(minWidth: 44 * s, minHeight: 40 * s)
                  : null,
              alignment: widget.compact ? Alignment.center : null,
              padding: EdgeInsets.symmetric(horizontal: 8 * s),
              decoration: BoxDecoration(
                // Un voile et non le blanc plein du menu : une ligne a trois
                // textes, qui se liraient mal en noir sur blanc.
                color: lit
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.transparent,
                borderRadius: radius,
                border: Border.all(
                  color: _focused ? AppColors.focus : Colors.transparent,
                  width: 2,
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Un bouton de la cloche : un filtre, ou une action sous une ligne.
/// [primary] : blanc plein, le choix en cours ou le geste attendu.
class NoticePanelButton extends StatelessWidget {
  const NoticePanelButton({
    super.key,
    required this.label,
    required this.scale,
    required this.onPressed,
    this.primary = false,
    this.round = false,
  });

  final String label;
  final double scale;
  final VoidCallback? onPressed;
  final bool primary;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final s = scale;
    final radius = BorderRadius.circular((round ? 22 : 12) * s);
    return Semantics(
      selected: round ? primary : null,
      child: TvFocusable(
        enabled: onPressed != null,
        focusScale: 1.0,
        borderRadius: radius,
        onSelect: onPressed,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            backgroundColor: primary
                ? AppColors.textPrimary
                : Colors.white.withValues(alpha: 0.09),
            foregroundColor:
                primary ? AppColors.background : AppColors.textPrimary,
            shape: RoundedRectangleBorder(borderRadius: radius),
            minimumSize: Size(0, 44 * s),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.symmetric(horizontal: 14 * s),
            textStyle: TextStyle(
              fontFamily: DefaultTextStyle.of(context).style.fontFamily,
              fontSize: AppType.subhead * s,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(label),
        ),
      ),
    );
  }
}
