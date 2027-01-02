import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/responsive.dart';

/// Ce que [StorageTarget] dit de lui à ce qu'il dessine.
typedef StorageTargetState = ({bool focused, bool hovered});

/// Une cible dessinée à la main (une puce, un en-tête de colonne, une ligne)
/// qui se clique, se touche, se vise au clavier et à la télécommande, et porte
/// un nom pour les lecteurs d'écran.
///
/// Le focus passe par [TvFocusable], le seul système de focus de l'app
/// (ADR-0110), qui dessine aussi l'anneau. Le nom et l'état remplacent la
/// sémantique de l'enfant : une ligne de tableau se lit d'un trait plutôt que
/// case par case.
class StorageTarget extends StatefulWidget {
  const StorageTarget({
    super.key,
    required this.label,
    required this.onTap,
    required this.builder,
    this.value,
    this.hint,
    this.selected,
    this.checked,
    this.mixed = false,
    this.button = true,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    this.showRing = true,
    this.onFocusChange,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
  });

  /// Ce qu'un lecteur d'écran annonce.
  final String label;

  /// L'état annoncé après le nom (« Ordre décroissant »).
  final String? value;

  /// Ce que fait l'appui, quand le nom ne suffit pas à le dire.
  final String? hint;

  /// Nul : la cible est là mais ne fait rien, et ne prend pas le focus.
  final VoidCallback? onTap;

  /// L'appui long du doigt, ou le menu de la télécommande.
  final VoidCallback? onLongPress;

  final bool? selected;

  /// Non nul : la cible est une case. [mixed] : en partie cochée.
  final bool? checked;
  final bool mixed;

  /// Faux pour une case ou un onglet, qui n'est pas un bouton.
  final bool button;

  final FocusNode? focusNode;
  final bool autofocus;

  /// Faux quand l'anneau de focus se dessine ailleurs ([onFocusChange]).
  final bool showRing;
  final ValueChanged<bool>? onFocusChange;
  final BorderRadius borderRadius;
  final Widget Function(BuildContext context, StorageTargetState state) builder;

  @override
  State<StorageTarget> createState() => _StorageTargetState();
}

class _StorageTargetState extends State<StorageTarget> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      container: true,
      button: widget.button,
      enabled: enabled,
      selected: widget.selected,
      checked: widget.checked,
      mixed: widget.checked == null ? null : widget.mixed,
      label: widget.label,
      value: widget.value,
      hint: widget.hint,
      onTap: widget.onTap,
      onLongPress: enabled ? widget.onLongPress : null,
      excludeSemantics: true,
      child: TvFocusable(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        enabled: enabled,
        // Pas d'agrandissement : ces cibles se touchent, et grandir les
        // ferait mordre sur leurs voisines.
        focusScale: 1,
        borderRadius: widget.borderRadius,
        showRing: widget.showRing,
        onSelect: widget.onTap,
        onContextMenu: widget.onLongPress,
        onFocusChange: (focused) {
          if (!mounted) return;
          if (_focused != focused) setState(() => _focused = focused);
          widget.onFocusChange?.call(focused);
        },
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onLongPress: enabled ? widget.onLongPress : null,
            child: widget.builder(
              context,
              (focused: _focused, hovered: _hovered && enabled),
            ),
          ),
        ),
      ),
    );
  }
}

/// Une case à cocher du gestionnaire : [value] nul pour « en partie ».
///
/// Pas la `Checkbox` de Material : son focus n'est qu'un disque teinté à
/// l'accent, la couleur même d'une case cochée, et du canapé on ne savait pas
/// laquelle on visait.
class StorageCheckbox extends StatelessWidget {
  const StorageCheckbox({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.autofocus = false,
    this.plain = false,
  });

  final bool? value;

  /// Voir [StorageCheckMark.plain].
  final bool plain;

  /// « Sélectionner Dune », « Tout sélectionner ».
  final String label;
  final VoidCallback? onChanged;
  final bool autofocus;

  /// Le côté de la cible : celui d'un doigt, la case reste de 20 px.
  static double extentOf(BuildContext context) =>
      AppLayout.minTouchTarget(context);

  @override
  Widget build(BuildContext context) {
    final extent = extentOf(context);
    return StorageTarget(
      label: label,
      button: false,
      checked: value ?? false,
      mixed: value == null,
      onTap: onChanged,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(extent / 2),
      builder: (context, state) => SizedBox.square(
        dimension: extent,
        child: Center(
          child:
              StorageCheckMark(value: value, lit: state.hovered, plain: plain),
        ),
      ),
    );
  }
}

/// Le dessin de la case, sans cible : une ligne qui se coche d'un bloc le
/// porte elle-même.
class StorageCheckMark extends StatelessWidget {
  const StorageCheckMark({
    super.key,
    required this.value,
    this.lit = false,
    this.plain = false,
  });

  final bool? value;
  final bool lit;

  /// Blanche une fois cochée, comme les puces choisies de l'écran d'ordinateur
  /// et du téléphone. Sur un téléviseur le blanc est au focus : elle y reste à
  /// l'accent.
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final on = value != false;
    final fill = plain ? AppColors.textPrimary : AppColors.accent;
    final ink = plain ? AppColors.background : AppColors.onAccent;
    return AnimatedContainer(
      duration: AppMotion.fade(context, AppMotion.micro),
      curve: AppMotion.curve,
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? fill : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: on
              ? fill
              : lit
                  ? AppColors.textSecondary
                  : AppColors.textMuted,
          width: 2,
        ),
      ),
      child: switch (value) {
        true => Icon(AppIcons.check, size: 12, color: ink),
        null => Container(width: 8, height: 2, color: ink),
        false => null,
      },
    );
  }
}

/// Dit pourquoi le bouton qu'elle enveloppe est grisé. Sans raison, rien.
class StorageBlockedTooltip extends StatelessWidget {
  const StorageBlockedTooltip({
    super.key,
    required this.reason,
    required this.child,
  });

  final String? reason;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reason = this.reason;
    if (reason == null) return child;
    return Tooltip(message: reason, child: child);
  }
}

/// Un bloc à lire, sur lequel la télécommande s'arrête.
///
/// Le focus ne va que sur ce qui s'actionne : sur un téléviseur, une liste de
/// comptes ou de raisons d'échec plus haute que l'écran ne pouvait pas défiler
/// jusqu'à sa fin. Ailleurs, le bloc reste ce qu'il est.
class StorageReadable extends StatelessWidget {
  const StorageReadable({super.key, required this.child, this.radius = 12});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (!TvScope.of(context)) return child;
    return TvFocusable(
      focusScale: 1,
      borderRadius: BorderRadius.circular(radius),
      // Rien à faire : s'arrêter dessus suffit, c'est ce qui le fait défiler.
      onSelect: () {},
      child: child,
    );
  }
}
