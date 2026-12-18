import 'dart:ui';
import 'dart:math' as math;

import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:material_ui/material_ui.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_motion.dart';
import '../../theme/lite_mode.dart';
import '../../tv/input/tv_field_key_handler.dart';
import '../../tv/nav/onyx_dpad.dart' show TvNavScope;
import '../../tv/nav/tv_focusable.dart';
import '../../tv/tv_deferred_keyboard.dart';
import '../../tv/tv_mode.dart';
import '../../utils/app_platform.dart';
import '../../utils/responsive.dart';
import 'onyx_mark.dart';
import 'onyx_wordmark.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';

/// Si le verre floute ce qu'il recouvre.
///
/// Pas sur un téléviseur LG (ADR-0076). CanvasKit y floute en WebGL, sur le
/// processeur graphique du téléviseur, et l'en-tête de l'accueil couvre toute
/// la largeur d'un bandeau et d'affiches qui bougent : le flou est refait à
/// chaque image. C'est le premier suspect de l'accueil qui ne suivait plus la
/// télécommande. Le verre y devient un voile plus dense, qui garde le texte
/// lisible sans rien relire de dessous.
///
/// Ni en mode léger (ADR-0086) : une Apple TV HD paie le même prix pour la
/// même raison, et un Direct Play derrière garde la puce pour lui.
///
/// Ni sur le web, quel qu'il soit (ADR-0153) : le webOS n'est que le cas le
/// pire d'un même moteur. CanvasKit relit et refloute l'écran de chaque
/// `BackdropFilter` à chaque image, sur la carte graphique du navigateur, et
/// un ordinateur aussi saccadait dès que la barre du haut flottait sur une
/// rangée d'affiches. Le verre y est le voile dense, déjà dessiné pour le
/// webOS. `ImageFiltered` (flou d'image) est aussi coupé : sur le web il se
/// refait à chaque image, au lieu d'être rastérisé une fois.
bool glassBlurs(BuildContext context) =>
    glassBlursFor(isWeb: AppPlatform.isWeb, isLite: LiteScope.of(context));

/// La règle de [glassBlurs], sans contexte ni plateforme : le test la joue
/// sur une machine qui n'est pas un navigateur.
@visibleForTesting
bool glassBlursFor({required bool isWeb, required bool isLite}) =>
    !isWeb && !isLite;

/// Un flou de ce qui est dessous, qui s'efface là où le verre ne floute pas
/// ([glassBlurs]). Pour les panneaux posés sur le film : leur fond est déjà
/// assez dense pour porter le texte sans lui.
class GlassBlur extends StatelessWidget {
  final double sigma;
  final Widget child;

  const GlassBlur({super.key, required this.sigma, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!glassBlurs(context)) return child;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: child,
    );
  }
}

/// Full-width frosted strip — must float above scrolling content to blur it.
///
/// Partage le fond du [BackdropGroup] ambiant quand il y en a un, et se
/// comporte comme un flou ordinaire sinon — voir l'ADR-0025.
class GlassHeaderStrip extends StatelessWidget {
  final Widget child;

  const GlassHeaderStrip({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final blurs = glassBlurs(context);
    final veil = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: blurs ? 0.35 : 0.85),
            Colors.black.withValues(alpha: blurs ? 0.12 : 0.55),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: child,
    );
    if (!blurs) return veil;
    return ClipRect(
      child: BackdropFilter.grouped(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: veil,
      ),
    );
  }
}

/// Frosted panel for dropdowns and floating elements.
///
/// [dense] pour un panneau qui porte du texte secondaire : le voile léger
/// laissait les affiches claires dessous passer à travers (le « Movie » des
/// résultats de recherche devenait illisible).
class GlassSurface extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final bool dense;

  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.padding,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final blurs = glassBlurs(context);
    final veil = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.black
            .withValues(alpha: blurs ? (dense ? 0.78 : 0.45) : 0.88),
        borderRadius: borderRadius,
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: child,
    );
    if (!blurs) return veil;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: veil,
      ),
    );
  }
}

/// Minimal inline search field — no nested blur (avoids the "sunken" look).
class GlassSearchInput extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final String hint;
  final bool focused;
  final bool hasText;

  /// False pour un champ qui ne doit pas se laisser attraper par le parcours du
  /// focus. Sur un téléviseur, prendre le focus fait ouvrir le clavier virtuel
  /// par Android — et un clavier plein écran ouvert au passage de la
  /// télécommande empêche d'atteindre quoi que ce soit après lui.
  final bool canRequestFocus;

  /// Voir [TextField.selectAllOnFocus]. Nul garde le défaut de la plateforme.
  final bool? selectAllOnFocus;

  /// Vrai pour le champ de la page de recherche d'un téléviseur : il y est ce
  /// qu'on lit de loin, pas un champ parmi d'autres dans une barre.
  final bool large;

  /// L'icône de gauche ; nul garde la loupe. Le mode assistant de la
  /// recherche y met son étoile, pour qu'on voie à qui l'on parle.
  final IconData? leadingIcon;

  /// Ce qui suit la croix, au bout du champ : le bouton du mode assistant.
  final Widget? trailing;

  /// Le plus long texte que le champ accepte ; nul ne limite rien.
  final int? maxLength;

  /// Un clic hors du champ. Nul garde le défaut de Flutter, qui sur un
  /// ordinateur laisse le focus au champ.
  final TapRegionCallback? onTapOutside;

  /// La hauteur du champ, selon [large].
  static double heightFor({required bool large}) => large ? 48 : 34;

  const GlassSearchInput({
    super.key,
    required this.controller,
    required this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    required this.hint,
    this.focused = false,
    this.hasText = false,
    this.canRequestFocus = true,
    this.selectAllOnFocus,
    this.large = false,
    this.leadingIcon,
    this.trailing,
    this.maxLength,
    this.onTapOutside,
  });

  @override
  Widget build(BuildContext context) {
    final idleBorder = Colors.white.withValues(alpha: 0.1);
    final focusBorder = Colors.white.withValues(alpha: 0.22);
    final idleFill = Colors.white.withValues(alpha: 0.05);
    final focusFill = Colors.white.withValues(alpha: 0.1);
    final height = heightFor(large: large);
    final textSize = large ? AppType.title3 : AppType.subhead;
    final radius = BorderRadius.circular(height / 2);

    return Theme(
      data: Theme.of(context).copyWith(
        inputDecorationTheme: const InputDecorationTheme(
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
      child: SizedBox(
        height: height,
        child: TvFieldKeyHandler(
          controller: controller,
          canRequestFocus: canRequestFocus,
          onSubmitted: onSubmitted,
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            canRequestFocus: canRequestFocus,
            selectAllOnFocus: selectAllOnFocus,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            onTapOutside: onTapOutside,
            inputFormatters: maxLength == null
                ? null
                : [LengthLimitingTextInputFormatter(maxLength)],
            onEditingComplete: () {
              final query = controller.text.trim();
              if (query.isNotEmpty) {
                onSubmitted?.call(query);
              }
              // La touche « Rechercher » d'un clavier à l'écran le referme :
              // c'est le geste par défaut de Flutter, que fournir
              // `onEditingComplete` retire. Sur un iPhone, le clavier restait
              // donc ouvert sur les résultats (ADR-0141).
              if (TvDeferredKeyboard.usesTouchKeyboard(context)) {
                focusNode.unfocus();
              }
            },
            textInputAction: TextInputAction.search,
            cursorColor: AppColors.textPrimary,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: textSize,
              fontWeight: large ? FontWeight.w600 : FontWeight.w500,
              height: 1.2,
            ),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: focused ? focusFill : idleFill,
              hoverColor: Colors.transparent,
              hintText: hint,
              hintStyle: TextStyle(
                color: AppColors.textMuted.withValues(alpha: 0.7),
                fontSize: large ? AppType.headline : AppType.subhead,
                fontWeight: FontWeight.w400,
              ),
              prefixIcon: Icon(
                leadingIcon ?? AppIcons.search,
                size: large ? 22 : 17,
                color: AppColors.textSecondary
                    .withValues(alpha: focused ? 0.95 : 0.65),
              ),
              prefixIconConstraints:
                  BoxConstraints(minWidth: large ? 52 : 36, minHeight: height),
              suffixIcon: !hasText && trailing == null
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasText)
                          IconButton(
                            icon: Icon(
                              AppIcons.close,
                              size: 15,
                              color: AppColors.textMuted.withValues(alpha: 0.8),
                            ),
                            padding: EdgeInsets.zero,
                            constraints:
                                BoxConstraints(minWidth: 32, minHeight: height),
                            onPressed: onClear,
                          ),
                        if (trailing != null) trailing!,
                      ],
                    ),
              contentPadding: EdgeInsets.symmetric(vertical: large ? 12 : 9),
              enabledBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: idleBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: focusBorder),
              ),
              border: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: idleBorder),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GlassBrand extends StatelessWidget {
  final VoidCallback? onTap;

  /// Le téléphone n'affiche que la lentille : le nom prenait la place de la
  /// recherche, et il n'apparaissait que sur l'accueil.
  final bool showWordmark;

  const GlassBrand({super.key, this.onTap, this.showWordmark = true});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const OnyxMark(size: 28),
          if (showWordmark) ...[
            const SizedBox(width: 10),
            // Le wordmark dessiné de `brand/`, et non « ONYX » en capitales
            // espacées : composé dans la police de l'interface, le nom se lisait
            // comme un gabarit d'app.
            const OnyxWordmark(height: 12, shadow: true),
          ],
        ],
      ),
    );
  }
}

class GlassNavTab extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Fourni par la coquille, pour que la touche Retour d'une télécommande
  /// puisse ramener le focus sur l'onglet affiché.
  final FocusNode? focusNode;

  const GlassNavTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.focusNode,
  });

  @override
  State<GlassNavTab> createState() => _GlassNavTabState();
}

class _GlassNavTabState extends State<GlassNavTab> {
  bool _focused = false;
  bool _hovered = false;

  void _handleFocusChange(bool focused) {
    if (_focused != focused) setState(() => _focused = focused);
  }

  @override
  Widget build(BuildContext context) {
    // Sous dpad, c'est dpad qui tient le focus de l'onglet, pour en faire
    // l'entrée de l'en-tête quand il est affiché (ADR-0110) : l'`InkWell`
    // ne garde que le toucher et le survol. L'onglet dessine toujours son
    // propre focus, d'où ni anneau ni agrandissement de [TvFocusable].
    final dpad = TvNavScope.isActive(context);
    final tab = _buildTab(context, ownsFocus: !dpad);
    if (!dpad) return tab;
    return TvFocusable(
      focusNode: widget.focusNode,
      entry: widget.selected,
      onSelect: widget.onTap,
      onFocusChange: _handleFocusChange,
      showRing: false,
      focusScale: 1.0,
      child: tab,
    );
  }

  Widget _buildTab(BuildContext context, {required bool ownsFocus}) {
    final selected = widget.selected;
    // Le voile de focus de Material (10 % de blanc) ne se lit pas depuis un
    // canapé : sur un téléviseur l'onglet visé porte l'anneau de l'app.
    final ringed = _focused && TvScope.of(context);
    final lit = selected || ringed || _hovered;

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: AnimatedScale(
        scale: ringed ? 1.08 : 1.0,
        duration: AppMotion.move(context, AppMotion.micro),
        curve: AppMotion.curve,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            focusNode: ownsFocus ? widget.focusNode : null,
            canRequestFocus: ownsFocus,
            onFocusChange: ownsFocus ? _handleFocusChange : null,
            onHover: (hovered) {
              if (_hovered != hovered) setState(() => _hovered = hovered);
            },
            // Le survol se lit au texte qui s'éclaire, pas à un voile gris.
            hoverColor: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            child: AnimatedContainer(
              // `move`, not `fade`: this animates padding and decoration, so it
              // is geometry — the case reduced motion is meant to cancel.
              duration: AppMotion.move(context, AppMotion.micro),
              curve: AppMotion.curve,
              padding: const EdgeInsets.fromLTRB(12, 7, 12, 5),
              // La pilule pleine ne reste qu'au focus de la télécommande, où il
              // faut se voir de loin. L'onglet affiché, lui, se lit à son texte
              // et à un trait dessous (`PROJECT_DESIGN.md` §8) : une pilule
              // grise posée sur le verre faisait bouton de formulaire.
              decoration: BoxDecoration(
                color: ringed
                    ? Colors.white.withValues(alpha: 0.2)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: ringed ? AppColors.focus : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedDefaultTextStyle(
                    duration: AppMotion.fade(context, AppMotion.micro),
                    curve: AppMotion.curve,
                    // Fusionné et non remplacé : le style par défaut porte la
                    // police de l'app, qu'un `TextStyle` nu ferait retomber
                    // sur celle du système.
                    style: DefaultTextStyle.of(context).style.merge(TextStyle(
                          color: lit
                              ? AppColors.textPrimary
                              : AppColors.textSecondary.withValues(alpha: 0.9),
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          fontSize: AppType.subhead,
                          shadows: selected
                              ? null
                              : [
                                  Shadow(
                                    color: Colors.black.withValues(alpha: 0.4),
                                    blurRadius: 6,
                                  ),
                                ],
                        )),
                    child: Text(widget.label),
                  ),
                  const SizedBox(height: 4),
                  // Blanc et non bleu, comme la barre mobile : l'accent est le
                  // focus de la télécommande, et les deux ne doivent pas se
                  // confondre sur un téléviseur.
                  AnimatedContainer(
                    key: const ValueKey('nav-tab-indicator'),
                    duration: AppMotion.move(context, AppMotion.micro),
                    curve: AppMotion.curve,
                    width: selected ? 16 : 0,
                    height: 2,
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GlassIconButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  /// Le diamètre du disque dessiné. La zone qui reçoit le doigt, elle, ne
  /// descend jamais sous [AppLayout.minTouchTarget].
  final double size;

  const GlassIconButton({
    super.key,
    required this.child,
    this.onTap,
    this.size = 32,
  });

  @override
  State<GlassIconButton> createState() => _GlassIconButtonState();
}

class _GlassIconButtonState extends State<GlassIconButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    // Le disque garde sa taille de header (32–34 px, proportionné au texte des
    // onglets) ; c'est la cible autour qui grandit. À 32 px, le compte et la
    // recherche du header se manquaient au pouce — sous les 44 px d'Apple et
    // les 48 px de Material.
    final target = math.max(size, AppLayout.minTouchTarget(context));
    // Deux façons d'être visé par la télécommande : ce bouton a son propre
    // geste, ou il sert d'apparence à un menu (le compte) dont le focus est
    // tenu juste au-dessus de lui.
    final ancestorFocused = widget.onTap == null &&
        (Focus.maybeOf(context)?.hasPrimaryFocus ?? false);
    final ringed = TvScope.of(context) && (_focused || ancestorFocused);

    return AnimatedScale(
      scale: ringed ? 1.12 : 1.0,
      duration: AppMotion.move(context, AppMotion.micro),
      curve: AppMotion.curve,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          onFocusChange: (focused) {
            if (_focused != focused) setState(() => _focused = focused);
          },
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: target,
            child: Center(
              child: Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: ringed ? 0.18 : 0.08),
                ),
                // Par-dessus l'enfant : l'image de profil du compte fait 32 px
                // dans 34, et recouvrait l'anneau — le focus sur l'avatar
                // était invisible.
                foregroundDecoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: ringed
                        ? AppColors.focus
                        : Colors.white.withValues(alpha: 0.12),
                    width: ringed ? 2 : 1,
                  ),
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
