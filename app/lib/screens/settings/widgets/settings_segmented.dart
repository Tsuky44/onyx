import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../theme/focus_fill.dart';
import '../../../tv/tv_mode.dart';

/// Un choix parmi quelques options, en segments sur une piste.
///
/// Remplace les puces des réglages : le choix courant s'éclaire en blanc, comme
/// l'onglet ouvert de la barre d'Onyx, au lieu du voile bleu qui faisait de
/// l'accent une couleur de remplissage (PROJECT_DESIGN §6 : l'accent reste au
/// focus et à la progression).
class SettingsSegmented<T> extends StatelessWidget {
  const SettingsSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.dense = false,
  });

  /// Dans l'en-tête d'une carte, à la souris ou à la télécommande : plus bas,
  /// pour ne pas prendre la place du graphique. Jamais sous le doigt.
  final bool dense;

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;

  /// La largeur qu'il faut aux segments, pour décider s'ils tiennent au bout de
  /// la ligne ou passent dessous. Une estimation : la police n'est pas encore
  /// mesurée à ce moment.
  static double estimateWidth(Iterable<String> labels) =>
      labels.fold<double>(6, (sum, label) => sum + label.length * 7.5 + 26);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final (option, label) in options)
            SettingsSegmentButton(
              label: label,
              selected: option == value,
              dense: dense,
              onTap: onChanged == null ? null : () => onChanged!(option),
            ),
        ],
      ),
    );
  }
}

/// Un segment : le texte, éclairé quand il est choisi, rempli de blanc quand
/// la télécommande est dessus ([FocusFill]).
class SettingsSegmentButton extends StatefulWidget {
  const SettingsSegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.dense = false,
  });

  final bool dense;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<SettingsSegmentButton> createState() => _SettingsSegmentButtonState();
}

class _SettingsSegmentButtonState extends State<SettingsSegmentButton> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isTv = TvScope.of(context);
    final filled = _focused && isTv;
    final selected = widget.selected;
    final background = filled
        ? FocusFill.fill
        : selected
            ? Colors.white.withValues(alpha: 0.16)
            : _hovered
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.transparent;
    final ink = filled
        ? FocusFill.ink
        : selected
            ? AppColors.textPrimary
            : AppColors.textSecondary;

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(8),
        focusColor: Colors.transparent,
        hoverColor: Colors.transparent,
        onHover: (value) => setState(() => _hovered = value),
        onFocusChange: (value) => setState(() => _focused = value),
        child: AnimatedContainer(
          duration: AppMotion.fade(context, AppMotion.micro),
          curve: AppMotion.curve,
          constraints:
              BoxConstraints(minHeight: widget.dense ? 26 : 32, minWidth: 34),
          padding: EdgeInsets.symmetric(
              horizontal: widget.dense ? 9 : 12,
              vertical: widget.dense ? 2 : 6),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _focused && !isTv
                  ? AppColors.focus.withValues(alpha: 0.8)
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          // Centré sans s'étirer : un `alignment` sur le conteneur lui ferait
          // prendre toute la largeur du `Wrap`, un segment par ligne.
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              widget.label,
              style: TextStyle(
                color: ink,
                fontSize: widget.dense ? AppType.footnote : AppType.subhead,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
