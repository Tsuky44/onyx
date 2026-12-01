import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../theme/app_type.dart';
import '../../../../tv/tv_focus.dart';
import '../../../../tv/nav/tv_region.dart';
import '../../playback/skip_segments.dart';
import '../../playback/timeline_previews.dart';
import 'onyx_chrome_theme.dart';
import 'onyx_skip_intro_strip.dart';

/// Skip-intro affordance: a bordered pill above the controls, shown
/// only while an intro — or the recap before it — is playing.
///
/// While [autoSkipIn] is set the pill fills from the left over that time, the
/// way the next-episode pill does: what is on screen says how long is left
/// before the intro skips itself.
///
/// Quand le fichier a les images de la barre de lecture ([previews]), ce
/// compte à rebours se montre en pellicule : les images du passage filent
/// dans une fenêtre de la pastille, et celle de l'arrivée s'ouvre en plein
/// écran au moment du saut. Voir
/// `docs/adr/2026-12-01-fytroz-passer-l-intro-en-pellicule.md`.
class OnyxSkipIntroButton extends StatefulWidget {
  final VoidCallback onPressed;
  final OnyxChromeMetrics metrics;

  /// How long the countdown lasts, or null when nothing is counting down — the
  /// preference is off, or someone touched the player and the skip is theirs
  /// to ask for.
  final Duration? autoSkipIn;

  /// Le pointeur entre sur la pastille (vrai) ou en sort (faux). Le compte à
  /// rebours, qui est au lecteur, attend sous le pointeur et repart de zéro
  /// quand il s'en va : la pastille arrête son remplissage et le reprend du
  /// début en même temps.
  final ValueChanged<bool>? onHoldChanged;

  /// Ce que la pastille saute : seul son libellé en dépend.
  final SkipSegment segment;

  const OnyxSkipIntroButton({
    super.key,
    required this.onPressed,
    required this.metrics,
    this.autoSkipIn,
    this.onHoldChanged,
    this.segment = SkipSegment.intro,
    this.capsule = false,
    this.previews,
    this.position,
    this.target,
  });

  /// Les images de la barre de lecture, pour la pellicule. Nul : la pastille
  /// garde son simple remplissage.
  final TimelinePreviews? previews;

  /// Où en est la lecture, et où le saut arrive : les deux bouts de la
  /// pellicule. [position] n'est lue qu'à l'apparition de la pastille.
  final Duration? position;
  final Duration? target;

  /// La capsule de verre du lecteur d'Apple, sur téléviseur (ADR-0124), au
  /// lieu du rectangle à liseré.
  final bool capsule;

  /// À partir d'où l'arrivée s'ouvre. Un peu avant la fin : le lecteur retire
  /// la pastille à l'instant du saut, parfois une image avant que son
  /// remplissage n'ait fini, et l'arrivée ne se serait alors jamais ouverte.
  /// La pellicule est déjà posée sur sa dernière image à ce moment-là, et
  /// l'image du film est déjà noire (`IntroSkipFade.lead`).
  static const double arrivalAt = 0.96;

  @override
  State<OnyxSkipIntroButton> createState() => _OnyxSkipIntroButtonState();
}

class _OnyxSkipIntroButtonState extends State<OnyxSkipIntroButton>
    with SingleTickerProviderStateMixin {
  // Only draws the time left: the skip itself is the controller's, so a pill
  // that is rebuilt or off screen can neither skip twice nor fail to.
  late final AnimationController _fill = AnimationController(vsync: this);

  static const BorderRadius _square = BorderRadius.all(Radius.circular(6));
  static const BorderRadius _round = BorderRadius.all(Radius.circular(21));

  static const BorderRadius _window = BorderRadius.all(Radius.circular(16));

  BorderRadius get _radius => widget.capsule ? _round : _square;

  /// La pellicule de ce passage, prise une fois : les images ne glissent pas
  /// sous le défilement à mesure que la lecture avance.
  SkipIntroStrip? _strip;
  final GlobalKey _windowKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _fill.addListener(_onFill);
    widget.previews?.addListener(_onPreviews);
    _syncFill();
  }

  @override
  void didUpdateWidget(OnyxSkipIntroButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.previews != oldWidget.previews) {
      oldWidget.previews?.removeListener(_onPreviews);
      widget.previews?.addListener(_onPreviews);
      _strip = null;
    }
    // Une autre cible, c'est un autre passage (le récap, puis l'intro).
    if (widget.target != oldWidget.target) _strip = null;
    if (widget.autoSkipIn != oldWidget.autoSkipIn) _syncFill();
  }

  /// Le serveur vient de dire quelles images il a : la pellicule, qui
  /// l'attendait, peut se monter.
  void _onPreviews() {
    if (mounted && _strip == null && widget.autoSkipIn != null) {
      setState(() {});
    }
  }

  /// La pellicule, tant qu'un compte à rebours court et que le fichier a de
  /// quoi la remplir.
  SkipIntroStrip? _resolveStrip() {
    if (widget.autoSkipIn == null) return null;
    final position = widget.position;
    final target = widget.target;
    if (position == null || target == null) return null;
    return _strip ??= SkipIntroStrip.between(
      widget.previews,
      from: position,
      to: target,
    );
  }

  bool _arrived = false;

  void _onFill() {
    if (_fill.value < OnyxSkipIntroButton.arrivalAt) {
      _arrived = false;
      return;
    }
    if (_arrived || !_fill.isAnimating) return;
    _arrived = true;
    _playArrival();
  }

  /// L'image d'arrivée s'ouvre depuis sa place dans la fenêtre. Sans elle
  /// (pas de pellicule, ou pas encore chargée), le saut coupe comme avant.
  void _playArrival() {
    final image = _strip?.arrivalImage;
    final window = _windowKey.currentContext;
    if (image == null || window == null) return;
    final from = SkipIntroArrival.rectOf(
      window,
      within: SkipIntroStripWindow.arrivalRect,
    );
    if (from == null) return;
    SkipIntroArrival.play(context, image: image, from: from);
  }

  void _press() {
    // Pressée en route, la pellicule n'est pas sur l'arrivée : l'image s'ouvre
    // depuis toute la fenêtre.
    final image = _strip?.arrivalImage;
    final window = _windowKey.currentContext;
    if (image != null && window != null) {
      final from = SkipIntroArrival.rectOf(window);
      if (from != null) {
        SkipIntroArrival.play(context, image: image, from: from);
      }
    }
    widget.onPressed();
  }

  void _syncFill() {
    final duration = widget.autoSkipIn;
    if (duration == null) {
      _fill.stop();
      _fill.value = 0;
      return;
    }
    _fill.duration = duration;
    _fill.forward(from: 0);
  }

  void _hold(bool held) {
    if (widget.autoSkipIn == null) return;
    if (held) {
      _fill.stop();
    } else {
      _fill.forward(from: 0);
    }
    widget.onHoldChanged?.call(held);
  }

  @override
  void dispose() {
    widget.previews?.removeListener(_onPreviews);
    _fill.dispose();
    super.dispose();
  }

  String get _label => switch (widget.segment) {
        SkipSegment.recap => tr('Passer le récap'),
        SkipSegment.intro => tr('Passer l’intro'),
      };

  @override
  Widget build(BuildContext context) {
    final strip = _resolveStrip();
    if (strip != null) return _buildPellicule(strip);
    return TvFocusable(
      onSelect: widget.onPressed,
      borderRadius: _radius,
      focusScale: 1.06,
      child: Material(
        color: widget.capsule
            ? OnyxChromeTheme.skipIntroCapsule
            : Colors.black.withValues(alpha: 0.55),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: _radius,
          side: widget.capsule
              ? BorderSide.none
              : const BorderSide(color: OnyxChromeTheme.icon, width: 1.4),
        ),
        child: InkWell(
          borderRadius: _radius,
          onTap: widget.onPressed,
          onHover: _hold,
          child: Stack(
            children: [
              if (widget.autoSkipIn != null)
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _fill,
                    builder: (context, child) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: _fill.value,
                      child: child,
                    ),
                    child: const ColoredBox(
                      color: OnyxChromeTheme.progressBuffered,
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.capsule ? 22 : 18,
                  vertical: 10,
                ),
                child: Text(
                  _label,
                  style: TextStyle(
                    color: OnyxChromeTheme.iconActive,
                    fontSize: widget.metrics.skipIntroTextSize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// La pastille en pellicule : une fenêtre de verre, le libellé et les
  /// secondes à gauche, les images qui filent à droite, et un trait qui
  /// s'allonge au pied.
  Widget _buildPellicule(SkipIntroStrip strip) {
    final seconds = widget.autoSkipIn!.inSeconds;
    return TvFocusable(
      onSelect: _press,
      borderRadius: _window,
      focusScale: 1.06,
      child: Material(
        key: const ValueKey('skip-intro-pellicule'),
        color: OnyxChromeTheme.glassSurfaceDense,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: _window,
          side: BorderSide(color: OnyxChromeTheme.glassBorder),
        ),
        child: InkWell(
          borderRadius: _window,
          onTap: _press,
          onHover: _hold,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.keyboard_double_arrow_right_rounded,
                      size: 22,
                      color: OnyxChromeTheme.iconActive,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _label,
                      style: TextStyle(
                        color: OnyxChromeTheme.iconActive,
                        fontSize: widget.metrics.skipIntroTextSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 10),
                    _SecondsLeft(fill: _fill, seconds: seconds),
                    const SizedBox(width: 12),
                    SkipIntroStripWindow(
                      key: _windowKey,
                      strip: strip,
                      progress: _fill,
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 3,
                child: AnimatedBuilder(
                  animation: _fill,
                  builder: (context, child) => FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: _fill.value,
                    child: child,
                  ),
                  child: const ColoredBox(
                    color: OnyxChromeTheme.progressPlayed,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Les secondes qui restent avant le saut, lues sur le remplissage de la
/// pastille : sous le pointeur elles s'arrêtent avec lui.
class _SecondsLeft extends StatelessWidget {
  const _SecondsLeft({required this.fill, required this.seconds});

  final Animation<double> fill;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: OnyxChromeTheme.glassCard,
        borderRadius: BorderRadius.circular(11),
      ),
      child: AnimatedBuilder(
        animation: fill,
        builder: (context, _) {
          final left =
              (seconds * (1 - fill.value)).ceil().clamp(1, math.max(1, seconds));
          return Text(
            '$left',
            key: const ValueKey('skip-intro-seconds'),
            style: const TextStyle(
              color: OnyxChromeTheme.iconActive,
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          );
        },
      ),
    );
  }
}

/// La pastille à sa place : à droite, juste au-dessus de la barre du bas, la
/// même sur tous les chromes.
class OnyxSkipIntroSlot extends StatelessWidget {
  final VoidCallback onPressed;
  final OnyxChromeMetrics metrics;
  final Duration? autoSkipIn;
  final ValueChanged<bool>? onHoldChanged;
  final SkipSegment segment;

  /// Vrai sur le chrome télé : la pastille forme alors sa propre rangée pour
  /// le D-pad.
  final bool focusRow;

  const OnyxSkipIntroSlot({
    super.key,
    required this.onPressed,
    required this.metrics,
    this.autoSkipIn,
    this.onHoldChanged,
    this.segment = SkipSegment.intro,
    this.focusRow = false,
    this.capsule = false,
    this.previews,
    this.position,
    this.target,
  });

  /// Voir [OnyxSkipIntroButton.previews].
  final TimelinePreviews? previews;
  final Duration? position;
  final Duration? target;

  /// Voir [OnyxSkipIntroButton.capsule].
  final bool capsule;

  @override
  Widget build(BuildContext context) {
    final Widget button = OnyxSkipIntroButton(
      onPressed: onPressed,
      metrics: metrics,
      autoSkipIn: autoSkipIn,
      onHoldChanged: onHoldChanged,
      segment: segment,
      capsule: capsule,
      previews: previews,
      position: position,
      target: target,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(metrics.gutter, 0, metrics.gutter, 14),
      child: Align(
        alignment: Alignment.centerRight,
        child: focusRow ? TvRegion.controls(child: button) : button,
      ),
    );
  }
}
