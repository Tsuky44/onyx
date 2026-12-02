import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../theme/app_type.dart';
import '../../../../tv/tv_focus.dart';
import '../../../../tv/nav/tv_region.dart';
import '../../playback/skip_segments.dart';
import '../../playback/timeline_previews.dart';
import 'onyx_chrome_theme.dart';
import 'onyx_skip_intro_peek.dart';

/// Skip-intro affordance: a bordered pill above the controls, shown
/// only while an intro — or the recap before it — is playing.
///
/// While [autoSkipIn] is set the pill fills from the left over that time, the
/// way the next-episode pill does: what is on screen says how long is left
/// before the intro skips itself.
///
/// Quand le fichier a les images de la barre de lecture ([previews]), ce
/// compte à rebours a une fenêtre : le passage sauté y file en avance rapide,
/// puis elle se pose sur la suite du film, l'image où le saut arrive
/// (`SkipIntroPeekWindow`). Au saut, cette image grandit
/// jusqu'à devenir celle du film (`SkipArrivalFlight`) ; sans elle, l'image
/// s'éteint et revient (`IntroSkipFade`). Voir
/// `docs/adr/2026-12-02-fytroz-la-pastille-montre-la-suite.md`.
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

  /// Les images de la lecture, pour la fenêtre. Nul : la pastille garde son
  /// simple remplissage.
  final TimelinePreviews? previews;

  /// Où en est la lecture : l'avance rapide de la fenêtre part de là. Lue
  /// seulement quand le compte à rebours part.
  final Duration? position;

  /// Où le saut arrive : l'image que la fenêtre montre.
  final Duration? target;

  /// La capsule de verre du lecteur d'Apple, sur téléviseur (ADR-0124), au
  /// lieu du rectangle à liseré.
  final bool capsule;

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

  /// La fenêtre est à l'écran : l'image d'arrivée peut en sortir.
  bool _peeking = false;

  /// La fenêtre : c'est de là que l'image d'arrivée part.
  final GlobalKey _windowKey = GlobalKey();

  /// Où en était la lecture au départ du compte à rebours : le début de
  /// l'avance rapide, qui ne doit pas glisser avec la lecture.
  Duration? _from;

  @override
  void initState() {
    super.initState();
    widget.previews?.addListener(_onPreviews);
    widget.previews?.arrival?.attachOrigin(_arrivalOrigin);
    _syncFill();
  }

  @override
  void didUpdateWidget(OnyxSkipIntroButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.previews != oldWidget.previews) {
      oldWidget.previews?.removeListener(_onPreviews);
      oldWidget.previews?.arrival?.detachOrigin(_arrivalOrigin);
      widget.previews?.addListener(_onPreviews);
      widget.previews?.arrival?.attachOrigin(_arrivalOrigin);
    }
    // Un récap sauté débouche sur l'intro, parfois dans la même image : la
    // durée n'a pas changé, mais c'est un compte à rebours neuf. Sans repartir
    // du début, la pastille restait pleine, sur « 1 », pendant cinq secondes.
    if (widget.autoSkipIn != oldWidget.autoSkipIn ||
        widget.segment != oldWidget.segment) {
      _syncFill();
    }
  }

  /// Le serveur vient de dire s'il a des images : la fenêtre, qui
  /// l'attendait, peut se monter. Les images elles-mêmes ne redessinent que
  /// la fenêtre.
  void _onPreviews() {
    if (mounted && _wantsPeek != _peeking) setState(() {});
  }

  /// Une fenêtre, tant qu'un compte à rebours court et que la lecture a des
  /// images.
  bool get _wantsPeek =>
      widget.autoSkipIn != null &&
      widget.target != null &&
      widget.previews?.manifest != null;

  /// Où la fenêtre est, dans les coordonnées de l'écran. Nul sans fenêtre à
  /// l'écran : rien n'en sort.
  Rect? _arrivalOrigin() {
    final box = _windowKey.currentContext?.findRenderObject();
    if (!_peeking || box is! RenderBox || !box.attached || !box.hasSize) {
      return null;
    }
    // Deux coins plutôt qu'un coin et la taille : au focus de la télécommande,
    // la pastille grossit (`TvFocusable`), et la fenêtre avec elle.
    return Rect.fromPoints(
      box.localToGlobal(Offset.zero),
      box.localToGlobal(box.size.bottomRight(Offset.zero)),
    );
  }

  void _syncFill() {
    final duration = widget.autoSkipIn;
    if (duration == null) {
      _fill.stop();
      _fill.value = 0;
      return;
    }
    _from = widget.position;
    _fill.duration = duration;
    _fill.forward(from: 0);
  }

  void _hold(bool held) {
    if (widget.autoSkipIn == null) return;
    if (held) {
      _fill.stop();
    } else {
      // Le compte à rebours repart de zéro, l'avance rapide d'où l'on est.
      setState(() => _from = widget.position);
      _fill.forward(from: 0);
    }
    widget.onHoldChanged?.call(held);
  }

  @override
  void dispose() {
    widget.previews?.removeListener(_onPreviews);
    widget.previews?.arrival?.detachOrigin(_arrivalOrigin);
    _fill.dispose();
    super.dispose();
  }

  String get _label => switch (widget.segment) {
        SkipSegment.recap => tr('Passer le récap'),
        SkipSegment.intro => tr('Passer l’intro'),
      };

  @override
  Widget build(BuildContext context) {
    _peeking = _wantsPeek;
    if (_peeking) return _buildPeek(widget.previews!, widget.target!);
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

  /// La pastille à fenêtre : du verre, le libellé et les secondes à gauche,
  /// l'avance rapide vers la suite du film à droite, et un trait qui s'allonge
  /// au pied.
  Widget _buildPeek(TimelinePreviews previews, Duration target) {
    final seconds = widget.autoSkipIn!.inSeconds;
    return TvFocusable(
      onSelect: widget.onPressed,
      borderRadius: _window,
      focusScale: 1.06,
      child: Material(
        key: const ValueKey('skip-intro-peek'),
        color: OnyxChromeTheme.glassSurfaceDense,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: _window,
          side: BorderSide(color: OnyxChromeTheme.glassBorder),
        ),
        child: InkWell(
          borderRadius: _window,
          onTap: widget.onPressed,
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
                    SkipIntroPeekWindow(
                      key: _windowKey,
                      previews: previews,
                      from: _from ?? widget.position ?? target,
                      target: target,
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
