import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';
import '../../../../theme/focus_fill.dart';
import '../../../../tv/tv_focus.dart';
import '../../../../utils/window_controls.dart';
import '../../../../widgets/global/app_slider.dart';
import '../../../../widgets/global/optimistic_volume.dart';
import 'onyx_chrome_theme.dart';

// Les boutons du Chrome Onyx, sortis d'onyx_controls_layer.dart (ADR-0052).

/// Flat Chrome Onyx icon button, reachable three ways: pointer, finger, and D-pad.
///
/// The remote is the reason this is wrapped in a [TvFocusable] rather than
/// left as a bare [GestureDetector]. Nothing in this chrome used to request
/// focus, so on a television the only focusable widget in it was the volume
/// slider — the remote landed there and had nowhere else to go.
class OnyxIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final OnyxChromeMetrics metrics;

  /// Overrides [OnyxChromeMetrics.iconSize] (play/pause is larger).
  final double? size;

  /// Anchor for popups that open above this button.
  final GlobalKey? buttonKey;

  /// Supplied for the one button the remote is sent to on entry.
  final FocusNode? focusNode;

  /// Television treatment: the button under the remote is filled with the
  /// accent, which reads from across a room where a brighter icon does not.
  final bool isTv;

  /// Television only: a translucent disc even at rest, for the one button the
  /// transport is built around.
  final bool prominent;

  /// Le bouton rond du lecteur d'Apple (ADR-0124) : un disque de verre au
  /// repos, blanc à l'encre noire sous la télécommande, comme toute commande
  /// d'un téléviseur ([FocusFill], ADR-0112).
  final bool glass;

  /// Le menu que ce bouton ouvre est à l'écran : il reste allumé tant que le
  /// menu est là, pour dire d'où il vient (ADR-0130).
  final bool lit;

  /// Posé sur l'image elle-même, sans dégradé derrière lui : l'icône porte
  /// alors sa propre ombre, sans quoi elle disparaît sur un plan clair. Les
  /// commandes de lecture au milieu de l'écran (ADR-0136).
  final bool onPicture;

  const OnyxIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.metrics,
    this.size,
    this.buttonKey,
    this.focusNode,
    this.isTv = false,
    this.prominent = false,
    this.glass = false,
    this.lit = false,
    this.onPicture = false,
  });

  /// La place d'un bouton de verre : la cible d'un doigt, et l'écart qu'une
  /// télécommande voit entre deux boutons.
  static const double glassSize = 44;

  /// Le disque qui s'y dessine, et son icône : « un poil » plus petits que la
  /// cible, à la demande de l'utilisateur, sur un écran tenu en main (ADR-0136)
  /// comme sur un téléviseur (ADR-0137).
  static const double glassDisc = 38;
  static const double _glassIcon = 20;

  /// L'ombre d'une icône posée sur l'image. Voir [onPicture].
  static const List<Shadow> _pictureShadow = [
    Shadow(
      color: OnyxChromeTheme.glassShadow,
      blurRadius: 14,
      offset: Offset(0, 2),
    ),
  ];

  @override
  State<OnyxIconButton> createState() => _OnyxIconButtonState();
}

class _OnyxIconButtonState extends State<OnyxIconButton> {
  bool _hovered = false;

  /// Owned when the chrome does not hand one in. The highlight is read from
  /// the node itself rather than from a flag kept in step with focus
  /// callbacks: a callback reports a *change*, and a node that arrives already
  /// focused, or moves between buttons, never produces one — which is how a
  /// button could hold the remote without lighting up.
  FocusNode? _ownedNode;

  FocusNode get _node =>
      widget.focusNode ?? (_ownedNode ??= FocusNode(debugLabel: 'onyx-button'));

  @override
  void dispose() {
    _ownedNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final glass = widget.glass;
    final iconSize =
        widget.size ?? (glass ? OnyxIconButton._glassIcon : m.iconSize);
    // The box grows with an oversized icon so play/pause is not clipped.
    final box = glass
        ? OnyxIconButton.glassSize
        : iconSize > m.iconSize
            ? iconSize + 18
            : m.hitSize;

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: TvFocusable(
        focusNode: _node,
        onSelect: widget.onPressed,
        // A circle, so the ring hugs a round icon instead of boxing it.
        borderRadius: BorderRadius.circular(box / 2),
        // The television fill replaces the ring.
        showRing: !widget.isTv,
        // Slightly more than the app's cards get: an icon is a much smaller
        // thing to spot from a sofa, and the box has enough padding around it
        // that growing it never reaches its neighbour.
        focusScale: widget.isTv ? 1.15 : 1.12,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            key: widget.buttonKey,
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            child: ListenableBuilder(
              listenable: _node,
              builder: (context, _) {
                final focused = _node.hasFocus;
                final active = _hovered || focused;
                // Sous la télécommande, ou tant que son menu est ouvert.
                final filled = (widget.isTv && focused) || widget.lit;
                final Color? disc = filled
                    ? (glass ? FocusFill.fill : AppColors.accent)
                    : widget.prominent || glass
                        ? Colors.white.withValues(alpha: glass ? 0.18 : 0.16)
                        : null;
                // La cible garde sa taille ; seul le disque rétrécit.
                final drawn = glass ? OnyxIconButton.glassDisc : box;
                return SizedBox(
                  width: box,
                  height: box,
                  child: Center(
                    child: AnimatedContainer(
                      duration: AppMotion.focus,
                      curve: AppMotion.curve,
                      width: drawn,
                      height: drawn,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: disc ?? Colors.transparent,
                        boxShadow: filled
                            ? [
                                BoxShadow(
                                  color: glass
                                      ? const Color(0x59000000)
                                      : AppColors.accent
                                          .withValues(alpha: 0.45),
                                  blurRadius: glass ? 14 : 18,
                                  offset:
                                      glass ? const Offset(0, 4) : Offset.zero,
                                ),
                              ]
                            : null,
                      ),
                      child: Icon(
                        widget.icon,
                        size: iconSize,
                        shadows: widget.onPicture
                            ? OnyxIconButton._pictureShadow
                            : null,
                        color: filled && glass
                            ? FocusFill.ink
                            : active
                                ? OnyxChromeTheme.iconActive
                                : OnyxChromeTheme.icon,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Mute toggle plus an always-visible slider.
///
/// Muting has to remember where the volume was: setting it to 0 and back to a
/// hardcoded default would quietly change the user's level.
class OnyxVolumeControl extends StatefulWidget {
  final double volume;
  final ValueChanged<double> onChanged;
  final OnyxChromeMetrics metrics;

  /// False on narrow chromes, where only the mute button is shown.
  final bool showSlider;

  /// La capsule de verre du chrome d'une souris (ADR-0139) : le bouton muet
  /// et son curseur dans une même pastille, à la hauteur d'un disque de verre.
  final bool glass;

  const OnyxVolumeControl({
    super.key,
    required this.volume,
    required this.onChanged,
    required this.metrics,
    required this.showSlider,
    this.glass = false,
  });

  @override
  State<OnyxVolumeControl> createState() => _OnyxVolumeControlState();
}

class _OnyxVolumeControlState extends State<OnyxVolumeControl> {
  static const double _thumbRadius = 6;

  /// Le verre entre le pouce à 100 % et le bout de la capsule.
  static const double _capsuleTail = 16;

  double _lastAudible = 100;
  final OptimisticVolume _shown = OptimisticVolume();

  IconData _icon(double volume) {
    if (volume <= 0) return Icons.volume_off_rounded;
    if (volume < 50) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  void _setVolume(double v) {
    setState(() => _shown.request(v));
    widget.onChanged(v);
  }

  void _toggleMute(double volume) {
    if (volume > 0) {
      _lastAudible = volume;
      _setVolume(0);
    } else {
      _setVolume(_lastAudible <= 0 ? 100 : _lastAudible);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final volume = _shown.resolve(widget.volume);

    final capsule = widget.glass && widget.showSlider;
    Widget mute = OnyxIconButton(
      key: const ValueKey('onyx-mute'),
      icon: _icon(volume),
      tooltip: volume <= 0 ? tr('Rétablir le son') : tr('Couper le son'),
      metrics: m,
      // Seul, c'est un disque de verre comme ses voisins ; avec son curseur,
      // la capsule est le verre des deux.
      glass: widget.glass && !widget.showSlider,
      size: capsule ? OnyxIconButton._glassIcon : null,
      onPressed: () => _toggleMute(volume),
    );
    // Dans la capsule, le bouton muet est un carré de la hauteur du verre :
    // son icône tombe au centre de l'arrondi gauche au lieu de flotter dans
    // une case de 44 plus large que la pastille.
    if (capsule) {
      mute = SizedBox.square(dimension: OnyxIconButton.glassDisc, child: mute);
    }
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mute,
        if (widget.showSlider)
          SizedBox(
            width: m.isCompact ? 90 : 130,
            child: SliderTheme(
              data: const SliderThemeData(
                trackHeight: 3,
                activeTrackColor: OnyxChromeTheme.progressPlayed,
                inactiveTrackColor: OnyxChromeTheme.progressTrack,
                thumbColor: OnyxChromeTheme.progressPlayed,
                overlayColor: Colors.white24,
                thumbShape:
                    RoundSliderThumbShape(enabledThumbRadius: _thumbRadius),
                overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
              ),
              child: AppSlider(
                value: volume,
                max: 100,
                semanticLabel: tr('Volume'),
                onChanged: (v) {
                  if (v > 0) _lastAudible = v;
                  _setVolume(v);
                },
              ),
            ),
          ),
      ],
    );
    if (!capsule) return row;
    return SizedBox(
      height: OnyxIconButton.glassSize,
      child: Center(
        child: Container(
          height: OnyxIconButton.glassDisc,
          // Le curseur se serre contre l'icône et laisse au pouce à 100 % une
          // vraie marge avant l'arrondi droit : posé au centre de l'arrondi,
          // il paraissait collé au bord.
          padding: const EdgeInsets.only(right: _capsuleTail),
          decoration: const BoxDecoration(
            color: OnyxChromeTheme.glassControl,
            borderRadius: BorderRadius.all(
              Radius.circular(OnyxIconButton.glassDisc / 2),
            ),
          ),
          child: row,
        ),
      ),
    );
  }
}

/// Les boutons qui agissent sur la fenêtre, à l'extrémité de la barre : image
/// dans l'image (là où elle existe) puis plein écran. Chacun est précédé de
/// l'écart de grappe.
List<Widget> onyxWindowButtons({
  required OnyxChromeMetrics metrics,
  required VoidCallback onToggleFullscreen,
  VoidCallback? onTogglePictureInPicture,
  bool glass = false,
}) {
  return [
    if (onTogglePictureInPicture != null) ...[
      SizedBox(width: metrics.clusterGap),
      OnyxIconButton(
        key: const ValueKey('onyx-picture-in-picture'),
        icon: Icons.picture_in_picture_alt_rounded,
        tooltip: tr('Image dans l’image'),
        metrics: metrics,
        glass: glass,
        onPressed: onTogglePictureInPicture,
      ),
    ],
    SizedBox(width: metrics.clusterGap),
    // L'icône suit la fenêtre et non le dernier clic : glisser l'image ou
    // Échap font aussi sortir du plein écran.
    ValueListenableBuilder<WindowFrameState>(
      valueListenable: WindowControls.frameState,
      builder: (context, frame, _) => OnyxIconButton(
        key: const ValueKey('onyx-fullscreen'),
        icon: frame.fullScreen
            ? Icons.fullscreen_exit_rounded
            : Icons.fullscreen_rounded,
        tooltip: frame.fullScreen
            ? tr('Quitter le plein écran')
            : tr('Plein écran'),
        metrics: metrics,
        glass: glass,
        onPressed: onToggleFullscreen,
      ),
    ),
  ];
}
