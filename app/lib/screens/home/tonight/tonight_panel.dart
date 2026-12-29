import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/media.dart';
import '../../../models/tonight_idea.dart';
import '../../../providers/tonight_provider.dart';
import '../../../services/notices/notices.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../widgets/global/hero/hero_actions.dart';
import 'tonight_art.dart';
import 'tonight_text.dart';

/// Une idée pour ce soir : son décor, son titre et ses trois boutons.
///
/// Ouvert, le panneau montre tout. Replié dans l'accordéon d'un grand écran
/// ([onWake] non nul), il ne garde qu'une bande du décor et le titre ; le
/// survoler, le toucher ou y amener la télécommande l'ouvre.
///
/// Le contenu est mis en page à la taille du panneau ouvert et le bord le coupe :
/// rien ne se recompose pendant que le panneau grandit.
class TonightPanel extends StatefulWidget {
  const TonightPanel({
    super.key,
    required this.idea,
    required this.tonight,
    required this.size,
    required this.isTv,
    required this.onPlay,
    required this.onOpen,
    this.open = true,
    this.foldedWidth = 0,
    this.onWake,
    this.drift,
    this.driftOffset,
  }) : assert((drift == null) == (driftOffset == null));

  final TonightIdea idea;
  final TonightProvider tonight;

  /// La taille du panneau ouvert.
  final Size size;
  final bool isTv;
  final void Function(Media title) onPlay;
  final void Function(Media title) onOpen;
  final bool open;

  /// La largeur du panneau replié.
  final double foldedWidth;
  final VoidCallback? onWake;

  /// Le défilement du carrousel d'un téléphone, et de combien le décor s'y
  /// attarde, entre -1 et 1 : il glisse moins vite que sa carte.
  final Listenable? drift;
  final double Function()? driftOffset;

  /// La place que les trois boutons demandent côte à côte.
  static const double _rowWidth = 450;

  static double _textScale(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body;

  static double _margin(bool large) => large ? 28 : 18;

  /// « Regarder » passe au-dessus des deux autres quand les trois ne tiennent
  /// pas sur une ligne.
  static bool stacksButtons(BuildContext context, double width) =>
      width - 2 * _margin(true) < _rowWidth * _textScale(context);

  /// Ce qu'un texte agrandi par l'appareil demande en plus de hauteur.
  static double extraHeight(BuildContext context) =>
      190 * math.max(0.0, _textScale(context) - 1);

  @override
  State<TonightPanel> createState() => _TonightPanelState();
}

class _TonightPanelState extends State<TonightPanel> {
  static const double _faded = 0.4;
  static const double _driftRoom = 28;

  /// Dès cette largeur, une bande repliée est une carte : son titre prend la
  /// taille et la marge qui vont avec.
  static const double _roomyBand = 320;
  static final BorderRadius _corners = BorderRadius.circular(22);

  final FocusNode _play = FocusNode(debugLabel: 'tonight-play');
  TonightAsk? _asked;
  bool _changed = false;
  late bool _alive = widget.open;

  @override
  void didUpdateWidget(TonightPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _alive = _alive || widget.open;
    if (oldWidget.idea.media.id != widget.idea.media.id) _changed = true;
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  void _wake() {
    if (!widget.open) widget.onWake?.call();
  }

  /// La télécommande arrive sur un panneau replié : il s'ouvre, et le focus
  /// passe à « Regarder », qui n'est atteignable qu'une fois le panneau ouvert.
  void _wakeAndFocus() {
    _wake();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.open) _play.requestFocus();
    });
  }

  /// « Autre idée » et « Déjà vu » : le panneau dit qu'il cherche, puis change de
  /// titre sur place. Un second appui pendant ce temps ne compte pas : il
  /// écarterait un titre que personne n'a encore lu.
  Future<void> _change(
    TonightAsk asked,
    Future<bool> Function(TonightIdea) ask,
  ) async {
    if (widget.tonight.busy) return;
    setState(() => _asked = asked);
    try {
      if (!await ask(widget.idea)) {
        Notices.confirm(
          tr('Plus d’autre idée ce soir'),
          tone: NoticeTone.info,
        );
      }
    } catch (e) {
      debugPrint('TonightPanel: idée suivante indisponible: $e');
      Notices.confirm(
        tr('Le serveur n’a pas répondu'),
        error: true,
      );
    } finally {
      if (mounted) setState(() => _asked = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.idea.media;
    final open = widget.open;
    final folds = widget.onWake != null;
    final onTap = open && !widget.isTv && _asked == null
        ? () => widget.onOpen(media)
        : null;
    final panel = ClipRRect(
      borderRadius: _corners,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: AppColors.surface),
          _art(context),
          const _Veil(),
          if (folds) ...[
            AnimatedOpacity(
              opacity: open ? 1 : 0,
              duration: AppMotion.fade(context, AppMotion.emphasis),
              child: const _SideVeil(),
            ),
            _FoldedTitle(
              title: media.title,
              shown: !open,
              roomy: widget.foldedWidth >= _roomyBand,
            ),
          ],
          // Au-dessus du décor : son voile de survol et de focus s'y voit. Au
          // téléviseur, seuls les boutons prennent le focus : une surface large
          // autour d'eux le leur disputerait.
          Material(
            type: MaterialType.transparency,
            child: MergeSemantics(
              child: Semantics(
                label: onTap == null ? null : tr('Voir la fiche'),
                button: onTap != null,
                child: InkWell(
                  onTap: onTap,
                  canRequestFocus: open && !widget.isTv,
                ),
              ),
            ),
          ),
          if (_asked == TonightAsk.seen)
            const IgnorePointer(
              child: Align(
                alignment: Alignment(0, -0.35),
                child: TonightSeenMark(),
              ),
            ),
          _content(context, large: folds),
          if (folds) _foldedTarget(media.title),
        ],
      ),
    );
    if (!folds) return panel;
    return MouseRegion(onEnter: (_) => _wake(), child: panel);
  }

  Widget _art(BuildContext context) {
    final drift = widget.drift;
    final offset = widget.driftOffset;
    final width = widget.size.width + (drift == null ? 0 : 2 * _driftRoom);
    final art = TonightArt(
      media: widget.idea.media,
      apiClient: widget.tonight.apiClient,
      // Une image 16:9 déborde d'un panneau plus haut que large.
      decodeWidth: math.max(width, widget.size.height * 16 / 9),
      // Un fond fixe au téléviseur, comme le bandeau (ADR-0154).
      alive: _alive && !widget.isTv && !AppMotion.reduced(context),
      dimmed: _asked != null,
    );
    return OverflowBox(
      minWidth: width,
      maxWidth: width,
      child: drift == null || offset == null
          ? art
          : AnimatedBuilder(
              animation: drift,
              child: art,
              builder: (context, child) => Transform.translate(
                offset: Offset(
                  AppMotion.reduced(context) ? 0 : _driftRoom * offset(),
                  0,
                ),
                child: child,
              ),
            ),
    );
  }

  Widget _content(BuildContext context, {required bool large}) {
    final open = widget.open;
    final idea = widget.idea;
    final asked = _asked;
    final margin = TonightPanel._margin(large);
    return IgnorePointer(
      ignoring: !open,
      child: ExcludeFocus(
        excluding: !open,
        child: ExcludeSemantics(
          excluding: !open,
          child: AnimatedOpacity(
            opacity: open ? 1 : 0,
            duration: AppMotion.fade(
                context, open ? AppMotion.unfold : AppMotion.micro),
            // Le texte attend que le panneau ait commencé à s'ouvrir.
            curve: open
                ? const Interval(0.35, 1, curve: AppMotion.curve)
                : AppMotion.curve,
            child: OverflowBox(
              alignment: Alignment.bottomLeft,
              minWidth: widget.size.width,
              maxWidth: widget.size.width,
              child: Padding(
                padding: EdgeInsets.all(margin),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Un clic sur le titre ouvre la fiche, comme sur l'image.
                    IgnorePointer(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: AnimatedSwitcher(
                          duration: AppMotion.fade(context),
                          switchInCurve: AppMotion.curve,
                          switchOutCurve: AppMotion.curve,
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.bottomLeft,
                            children: [
                              ...previous,
                              if (current != null) current,
                            ],
                          ),
                          child: asked == null
                              ? TonightText(
                                  key: ValueKey(
                                      '${idea.media.type.name}-${idea.media.id}'),
                                  idea: idea,
                                  large: large,
                                  arrives: _changed,
                                )
                              : TonightSearching(
                                  key: ValueKey(asked),
                                  show: idea.media.type == MediaType.show,
                                  ask: asked,
                                  large: large,
                                ),
                        ),
                      ),
                    ),
                    SizedBox(height: large ? 20 : 16),
                    _buttons(context, large: large),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buttons(BuildContext context, {required bool large}) {
    final tonight = widget.tonight;
    final searching = _asked != null;
    // Une seule recherche à la fois : les petits boutons des autres idées
    // s'effacent aussi. Aucun n'est désactivé, la télécommande y perdrait le
    // focus.
    final resting = tonight.busy ? _faded : 1.0;
    final play = AnimatedOpacity(
      opacity: searching ? _faded : 1,
      duration: AppMotion.fade(context),
      child: HeroPlayButton(
        label: tr('Regarder'),
        isTv: widget.isTv,
        focusNode: _play,
        onPressed: () {
          if (!searching) widget.onPlay(widget.idea.media);
        },
      ),
    );
    _SecondaryButton secondary(
      TonightAsk ask,
      IconData icon,
      String label,
      Future<bool> Function(TonightIdea) request,
    ) =>
        _SecondaryButton(
          icon: icon,
          label: label,
          isTv: widget.isTv,
          working: _asked == ask,
          opacity: _asked == ask ? 1 : resting,
          onPressed: () => _change(ask, request),
        );
    final another = secondary(TonightAsk.another, AppIcons.refresh,
        tr('Autre idée'), tonight.next);
    final seen = secondary(
        TonightAsk.seen, AppIcons.check, tr('Déjà vu'), tonight.markSeen);
    if (large && !TonightPanel.stacksButtons(context, widget.size.width)) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          play,
          const SizedBox(width: 10),
          another,
          const SizedBox(width: 10),
          seen,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        play,
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: another),
            const SizedBox(width: 10),
            Expanded(child: seen),
          ],
        ),
      ],
    );
  }

  /// Ce que le panneau replié offre à la télécommande, au doigt et au lecteur
  /// d'écran : un seul bouton, qui l'ouvre.
  Widget _foldedTarget(String title) => IgnorePointer(
        ignoring: widget.open,
        child: ExcludeSemantics(
          excluding: widget.open,
          child: TvFocusable(
            enabled: !widget.open,
            borderRadius: _corners,
            focusScale: 1,
            onSelect: _wakeAndFocus,
            onFocusChange: (focused) {
              if (focused) _wakeAndFocus();
            },
            child: Semantics(
              button: true,
              label: title,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _wake,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Assombrit le bas du décor, sous le texte.
class _Veil extends StatelessWidget {
  const _Veil();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              stops: const [0, 0.45, 0.85],
              colors: [
                AppColors.background.withValues(alpha: 0.95),
                AppColors.background.withValues(alpha: 0.6),
                AppColors.background.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      );
}

/// Assombrit la gauche d'un panneau large, où le texte est posé.
class _SideVeil extends StatelessWidget {
  const _SideVeil();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              stops: const [0, 0.66],
              colors: [
                AppColors.background.withValues(alpha: 0.75),
                AppColors.background.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      );
}

/// Le titre au bas d'un panneau replié.
class _FoldedTitle extends StatelessWidget {
  const _FoldedTitle({
    required this.title,
    required this.shown,
    required this.roomy,
  });

  final String title;
  final bool shown;
  final bool roomy;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: AppMotion.fade(context),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: roomy
                    ? EdgeInsets.all(TonightPanel._margin(true))
                    : const EdgeInsets.fromLTRB(16, 16, 12, 20),
                child: Text(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: roomy ? AppType.title1 : AppType.headline,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// « Autre idée » et « Déjà vu » : à côté du bouton de lecture, plus discrets.
class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({
    required this.icon,
    required this.label,
    required this.isTv,
    required this.working,
    required this.opacity,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool isTv;

  /// C'est lui qu'on vient de toucher : son icône tourne.
  final bool working;
  final double opacity;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: opacity,
        duration: AppMotion.fade(context),
        child: _button(),
      );

  Widget _button() => OutlinedButton.icon(
        onPressed: onPressed,
        icon: SizedBox.square(
          dimension: 20,
          child: working
              ? const Padding(
                  padding: EdgeInsets.all(2),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.textPrimary,
                  ),
                )
              : Icon(icon, size: 20),
        ),
        // Un texte agrandi par le téléphone rétrécit plutôt que de se couper.
        label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
        style: AppTheme.focusRinged(
          OutlinedButton.styleFrom(
            backgroundColor: AppColors.surfaceHover.withValues(alpha: 0.85),
            foregroundColor: AppColors.textPrimary,
            shape: const StadiumBorder(),
            minimumSize: Size(48, isTv ? 56 : 48),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
          resting: BorderSide.none,
        ),
      );
}
