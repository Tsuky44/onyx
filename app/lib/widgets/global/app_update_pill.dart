import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_type.dart';

/// Où en est la mise à jour, pour le dessin de [AppUpdatePill].
enum AppUpdatePillStage {
  /// Une version attend : la carte la propose.
  offer,

  /// Téléchargement ou installation : la carte se replie en pilule.
  working,

  /// Tout est prêt : la carte se redéploie, avec ou sans décompte.
  ready,

  /// Quelque chose a échoué : la carte dit quoi et propose de réessayer.
  failed,

  /// L'app se ferme : il ne reste qu'un rond qui tourne.
  restarting,
}

/// Un bouton de la carte déployée.
class AppUpdatePillAction {
  const AppUpdatePillAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;
}

/// La mise à jour de l'app, posée dans un coin de l'écran sans le bloquer
/// (ADR 2026-12-07-fytroz-la-mise-a-jour-est-une-pilule).
///
/// Une seule forme qui se déforme : une carte quand elle a besoin d'une
/// réponse (proposer, redémarrer, échec), une pilule pendant qu'elle
/// travaille, un rond quand l'app se ferme. Le bleu la remplit de gauche à
/// droite avec le téléchargement, puis la quitte avec le décompte du
/// redémarrage.
///
/// Ce widget ne fait que dessiner : c'est `app_update_dialog.dart` qui
/// télécharge, installe et compte.
class AppUpdatePill extends StatefulWidget {
  const AppUpdatePill({
    super.key,
    required this.stage,
    required this.title,
    required this.message,
    this.progress,
    this.countdown,
    this.countdownTotal = 10,
    this.secondary,
    this.primary,
    this.onCancel,
  });

  final AppUpdatePillStage stage;
  final String title;

  /// La ligne sous le titre : le débit pendant le téléchargement, ce qui va
  /// se passer sinon.
  final String message;

  /// La part téléchargée, de 0 à 1 ; null tant que le serveur n'a pas dit la
  /// taille, et pendant l'installation (la pilule est alors pleine).
  final double? progress;

  /// Les secondes avant le redémarrage, null sans décompte.
  final int? countdown;
  final int countdownTotal;

  final AppUpdatePillAction? secondary;
  final AppUpdatePillAction? primary;

  /// La croix de la pilule repliée.
  final VoidCallback? onCancel;

  /// La carte déployée, et la pilule repliée.
  static const double wideWidth = 400;
  static const double compactWidth = 360;
  static const double compactHeight = 56;
  static const double radius = 28;

  @override
  State<AppUpdatePill> createState() => _AppUpdatePillState();
}

class _AppUpdatePillState extends State<AppUpdatePill>
    with SingleTickerProviderStateMixin {
  /// Le va-et-vient de l'icône et du bord du bleu pendant le travail, et le
  /// tour du rond à la fermeture. Arrêté le reste du temps : une animation
  /// qui tourne sans rien montrer garde l'app éveillée.
  late final AnimationController _alive = AnimationController(
    vsync: this,
    duration: AppMotion.ambient,
  );

  bool get _moves =>
      widget.stage == AppUpdatePillStage.working ||
      widget.stage == AppUpdatePillStage.restarting;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAlive();
  }

  @override
  void didUpdateWidget(AppUpdatePill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stage != widget.stage) _syncAlive();
  }

  void _syncAlive() {
    final run = _moves && !AppMotion.reduced(context);
    if (run == _alive.isAnimating) return;
    if (run) {
      _alive.repeat();
    } else {
      _alive.stop();
    }
  }

  @override
  void dispose() {
    _alive.dispose();
    super.dispose();
  }

  /// Le niveau du bleu, et le temps qu'il met à l'atteindre. Pendant le
  /// décompte, il vise la seconde suivante en une seconde : la descente est
  /// continue, pas en marches.
  (double, Duration, Curve) _tide(BuildContext context) {
    final move = AppMotion.move(context);
    switch (widget.stage) {
      case AppUpdatePillStage.offer:
      case AppUpdatePillStage.failed:
      case AppUpdatePillStage.restarting:
        return (0, move, AppMotion.curve);
      case AppUpdatePillStage.working:
        // Sans part connue pendant le téléchargement, rien à remplir ; la
        // logique passe 1 dès l'installation.
        return (widget.progress ?? 0, move, AppMotion.curve);
      case AppUpdatePillStage.ready:
        final left = widget.countdown;
        if (left == null) return (1, move, AppMotion.curve);
        final total = math.max(1, widget.countdownTotal);
        return (
          ((left - 1) / total).clamp(0.0, 1.0),
          AppMotion.move(context, const Duration(seconds: 1)),
          Curves.linear,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final (level, duration, curve) = _tide(context);
    final move = AppMotion.move(context, AppMotion.emphasis);
    return Semantics(
      container: true,
      liveRegion: true,
      label: tr('Mise à jour d’Onyx'),
      child: _Arrival(
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(AppUpdatePill.radius),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.6),
                blurRadius: 64,
                offset: const Offset(0, 24),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: level),
                    duration: duration,
                    curve: curve,
                    builder: (context, value, _) => CustomPaint(
                      painter: _TidePainter(level: value, alive: _alive),
                    ),
                  ),
                ),
                AnimatedSize(
                  duration: move,
                  curve: AppMotion.curve,
                  alignment: Alignment.bottomRight,
                  child: AnimatedSwitcher(
                    duration: AppMotion.fade(context),
                    switchInCurve: AppMotion.curve,
                    switchOutCurve: AppMotion.curve,
                    // La forme qui part ne compte pas dans la taille : sans
                    // cela la carte attendait la fin du fondu pour se replier.
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        for (final child in previous)
                          Positioned(right: 0, bottom: 0, child: child),
                        if (current != null) current,
                      ],
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(widget.stage),
                      child: _content(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    switch (widget.stage) {
      case AppUpdatePillStage.working:
        return _Compact(pill: widget, alive: _alive);
      case AppUpdatePillStage.restarting:
        return SizedBox.square(
          dimension: AppUpdatePill.compactHeight,
          child: Center(
            child: RotationTransition(
              turns: _alive,
              child: const Icon(AppIcons.refresh,
                  size: 22, color: AppColors.textPrimary),
            ),
          ),
        );
      case AppUpdatePillStage.offer:
      case AppUpdatePillStage.ready:
      case AppUpdatePillStage.failed:
        return _Wide(pill: widget);
    }
  }
}

/// La carte monte de quelques points en apparaissant.
class _Arrival extends StatelessWidget {
  const _Arrival({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: AppMotion.fade(context, AppMotion.reveal),
      curve: AppMotion.curve,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, AppMotion.reduced(context) ? 0 : 24 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

/// Le bleu qui remplit la forme de gauche à droite. Son bord est arrondi et
/// respire tant qu'il avance ; pleine ou vide, la forme n'a plus de bord.
///
/// C'est l'accent en dégradé (« Comète », choisie sur prototype) : presque
/// éteint à gauche, lumineux vers le front. Le dégradé s'étire avec la
/// marée, si bien que le point le plus clair est toujours là où on lit
/// l'avancement. Même à son plus clair, le texte posé dessus garde plus de
/// 6:1 de contraste.
class _TidePainter extends CustomPainter {
  _TidePainter({required this.level, required this.alive})
      : super(repaint: alive);

  final double level;
  final Animation<double> alive;

  @override
  void paint(Canvas canvas, Size size) {
    if (level <= 0) return;
    if (level >= 1) {
      final full = Offset.zero & size;
      canvas.drawRect(full, _paintOver(full));
      return;
    }
    final breath =
        alive.isAnimating ? 3 * math.sin(alive.value * 2 * math.pi * 3) : 0.0;
    final edge = math.max(0.0, level * size.width + breath);
    if (edge <= 0) return;
    final round = Radius.circular(math.min(size.height / 2, edge));
    final tide = Rect.fromLTWH(0, 0, edge, size.height);
    canvas.drawRRect(
      RRect.fromRectAndCorners(tide, topRight: round, bottomRight: round),
      _paintOver(tide),
    );
  }

  /// Le dégradé tendu sur [tide] : sa queue à gauche, sa tête au front.
  Paint _paintOver(Rect tide) => Paint()
    ..shader = LinearGradient(
      colors: [
        AppColors.accent.withValues(alpha: _tail),
        AppColors.accent.withValues(alpha: _head),
      ],
    ).createShader(tide);

  static const _tail = 0.08;
  static const _head = 0.6;

  @override
  bool shouldRepaint(_TidePainter oldDelegate) => oldDelegate.level != level;
}

const _figures = [FontFeature.tabularFigures()];

/// La carte déployée : ce qui se passe, et les réponses possibles.
class _Wide extends StatelessWidget {
  const _Wide({required this.pill});

  final AppUpdatePill pill;

  @override
  Widget build(BuildContext context) {
    final failed = pill.stage == AppUpdatePillStage.failed;
    final countdown =
        pill.stage == AppUpdatePillStage.ready ? pill.countdown : null;
    final width = math.min(
      AppUpdatePill.wideWidth,
      MediaQuery.sizeOf(context).width - 32,
    );
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _Badge(
                  icon: failed
                      ? AppIcons.info
                      : pill.stage == AppUpdatePillStage.ready
                          ? AppIcons.refresh
                          : AppIcons.download,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pill.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (pill.message.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          pill.message,
                          // Un échec explique quoi faire : il a deux lignes.
                          maxLines: failed ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            // Clair et non gris : la ligne se lit aussi sur
                            // le bleu.
                            color: AppColors.textPrimary,
                            fontSize: AppType.subhead,
                            fontWeight: FontWeight.w500,
                            height: 1.35,
                            fontFeatures: _figures,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (countdown != null) ...[
                  const SizedBox(width: 12),
                  _Beat(
                    key: ValueKey(countdown),
                    child: Text(
                      '$countdown',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: AppType.display,
                        fontWeight: FontWeight.w800,
                        height: 1,
                        fontFeatures: _figures,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              // Deux libellés longs sur un téléphone étroit rétrécissent
              // plutôt que de déborder.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (pill.secondary != null)
                      _PillButton(action: pill.secondary!),
                    if (pill.secondary != null && pill.primary != null)
                      const SizedBox(width: 8),
                    if (pill.primary != null)
                      _PillButton(action: pill.primary!, primary: true),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La pilule repliée : le titre, le débit dessous, la part faite et la croix.
class _Compact extends StatelessWidget {
  const _Compact({required this.pill, required this.alive});

  final AppUpdatePill pill;
  final Animation<double> alive;

  @override
  Widget build(BuildContext context) {
    final progress = pill.progress;
    final width = math.min(
      AppUpdatePill.compactWidth,
      MediaQuery.sizeOf(context).width - 32,
    );
    return SizedBox(
      width: width,
      height: AppUpdatePill.compactHeight,
      child: Padding(
        padding: const EdgeInsets.only(left: 18, right: 6),
        child: Row(
          children: [
            AnimatedBuilder(
              animation: alive,
              child: const Icon(AppIcons.download,
                  size: 18, color: AppColors.textPrimary),
              builder: (context, child) => Transform.translate(
                offset: Offset(
                  0,
                  alive.isAnimating
                      ? 2.5 * math.sin(alive.value * 2 * math.pi * 2)
                      : 0,
                ),
                child: child,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pill.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                  if (pill.message.isNotEmpty)
                    Text(
                      pill.message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                        fontFeatures: _figures,
                      ),
                    ),
                ],
              ),
            ),
            if (progress != null && progress < 1) ...[
              const SizedBox(width: 8),
              Text(
                tr('{0} %', [(progress * 100).round()]),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w800,
                  fontFeatures: _figures,
                ),
              ),
            ],
            const SizedBox(width: 6),
            if (pill.onCancel != null)
              IconButton(
                onPressed: pill.onCancel,
                tooltip: tr('Annuler la mise à jour'),
                iconSize: 16,
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(44),
                  foregroundColor: AppColors.textPrimary,
                  backgroundColor: Colors.black.withValues(alpha: 0.45),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                ),
                icon: const Icon(AppIcons.close),
              ),
          ],
        ),
      ),
    );
  }
}

/// Le rond de l'icône, lisible sur le fond sombre comme sur le bleu.
class _Badge extends StatelessWidget {
  const _Badge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.45),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Icon(icon, size: 20, color: AppColors.textPrimary),
    );
  }
}

/// Le chiffre du décompte bat à chaque seconde : il arrive un peu gros et
/// reprend sa taille.
class _Beat extends StatelessWidget {
  const _Beat({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 1.25, end: 1),
      duration: AppMotion.reveal,
      curve: AppMotion.curve,
      child: child,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({required this.action, this.primary = false});

  final AppUpdatePillAction action;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: primary
          ? AppColors.textPrimary
          : Colors.black.withValues(alpha: 0.45),
      shape: StadiumBorder(
        side: primary
            ? BorderSide.none
            : BorderSide(color: Colors.white.withValues(alpha: 0.2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action.onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Center(
              widthFactor: 1,
              child: Text(
                action.label,
                style: TextStyle(
                  color: primary ? AppColors.background : AppColors.textPrimary,
                  fontSize: AppType.body,
                  fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
