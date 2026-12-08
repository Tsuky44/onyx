import 'package:material_ui/material_ui.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_type.dart';
import '../../tv/nav/tv_focusable.dart';

/// Le filet entre deux groupes de lignes du menu du compte.
class AccountMenuHairline extends StatelessWidget {
  const AccountMenuHairline({super.key, required this.scale});

  final double scale;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(vertical: 8 * scale),
        child: Container(height: 1, color: AppColors.glassBorder),
      );
}

/// Une ligne du menu du compte. Le focus et le survol la remplissent de blanc
/// à l'encre noire ; « Se déconnecter » reste rouge, sur fond rouge pâle.
///
/// Une icône ou un [leading] (la pastille d'un serveur) en tête, un
/// [subtitle] facultatif sous le libellé (14 px de plus, comme les menus
/// d'ADR-0130) et un [trailing] au bout.
class AccountMenuRow extends StatefulWidget {
  const AccountMenuRow({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    required this.scale,
    required this.onSelect,
    this.subtitle,
    this.trailing,
    this.semanticsLabel,
    this.expanded,
    this.first = false,
    this.destructive = false,
  }) : assert(icon != null || leading != null);

  final IconData? icon;
  final Widget? leading;
  final String label;
  final double scale;
  final VoidCallback onSelect;

  /// Une ligne sous le libellé : l'état d'un serveur.
  final Widget? subtitle;

  /// Au bout de la ligne : le chevron d'une partie qui se replie.
  final Widget Function(Color color)? trailing;

  /// Ce que lit le lecteur d'écran, quand le libellé seul ne suffit pas.
  final String? semanticsLabel;

  /// L'état d'une ligne qui déplie une partie du menu ; nul pour une action.
  final bool? expanded;

  /// Reçoit le focus à l'ouverture quand la rangée de profils ne le prend
  /// pas.
  final bool first;
  final bool destructive;

  @override
  State<AccountMenuRow> createState() => _AccountMenuRowState();
}

class _AccountMenuRowState extends State<AccountMenuRow> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.scale;
    final lit = _focused || _hovered;
    final destructive = widget.destructive;
    final Color background;
    final Color foreground;
    if (destructive) {
      background =
          lit ? AppColors.error.withValues(alpha: 0.16) : Colors.transparent;
      foreground = AppColors.error;
    } else {
      background = lit ? AppColors.textPrimary : Colors.transparent;
      foreground = lit ? AppColors.background : AppColors.textPrimary;
    }
    final quiet = lit || destructive ? foreground : AppColors.textSecondary;
    final fade = AppMotion.fade(context, AppMotion.micro);
    final subtitle = widget.subtitle;

    return Semantics(
      button: true,
      expanded: widget.expanded,
      label: widget.semanticsLabel ?? widget.label,
      excludeSemantics: true,
      child: TvFocusable(
        autofocus: widget.first,
        entry: widget.first,
        focusScale: 1.0,
        showRing: false,
        borderRadius: BorderRadius.circular(10 * s),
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
              duration: fade,
              curve: AppMotion.curve,
              height: (subtitle == null ? 40 : 54) * s,
              padding: EdgeInsets.symmetric(horizontal: 10 * s),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(10 * s),
              ),
              child: Row(
                children: [
                  widget.leading ??
                      Icon(widget.icon, size: 18 * s, color: quiet),
                  SizedBox(width: 12 * s),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: foreground,
                            fontSize: AppType.body * s,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (subtitle != null) ...[
                          SizedBox(height: 2 * s),
                          // L'état garde ses couleurs sur le gris, et passe à
                          // l'encre de la ligne quand elle s'allume.
                          DefaultTextStyle.merge(
                            style: TextStyle(color: quiet),
                            child: lit
                                ? ColorFiltered(
                                    colorFilter: ColorFilter.mode(
                                        foreground, BlendMode.srcIn),
                                    child: subtitle,
                                  )
                                : subtitle,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (widget.trailing case final trailing?) ...[
                    SizedBox(width: 8 * s),
                    trailing(quiet),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
