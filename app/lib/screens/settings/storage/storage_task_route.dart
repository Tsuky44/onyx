import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/responsive.dart';

/// Ce qui retient une fenêtre de suppression ouverte pendant qu'elle travaille.
///
/// La fermer pendant une suppression laisserait croire qu'elle est annulée,
/// ou finie : elle ne l'est ni l'un ni l'autre, le serveur efface. Un Retour,
/// un clic à côté ou Échap sont donc refusés, et la fenêtre dit pourquoi.
class StorageTaskGate extends ChangeNotifier {
  bool _busy = false;
  int _refusals = 0;

  /// Vrai : la fenêtre ne se referme pas.
  bool get busy => _busy;

  /// Le nombre de fermetures refusées depuis l'ouverture.
  int get refusals => _refusals;

  void hold() => _busy = true;

  void release() {
    if (!_busy) return;
    _busy = false;
    _refusals = 0;
    notifyListeners();
  }

  void refuse() {
    _refusals++;
    notifyListeners();
  }
}

/// Ouvre une petite fenêtre (une confirmation) tenue par [gate].
Future<T?> showStorageDialog<T>(
  BuildContext context, {
  required StorageTaskGate gate,
  required WidgetBuilder builder,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push<T>(_TaskPanelRoute<T>(
    gate: gate,
    builder: builder,
    side: false,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierLabel: tr('Fermer'),
  ));
}

/// Ouvre un volet tenu par [gate] : collé au bord droit sur un grand écran, la
/// page entière sur un téléphone et un téléviseur. Une page et non une fenêtre
/// sur téléviseur : seules les pages y passent à l'échelle (`TvUiScale`).
///
/// [builder] reçoit la couleur du fond où il se pose, pour ce qu'il épingle.
Future<T?> showStorageSheet<T>(
  BuildContext context, {
  required StorageTaskGate gate,
  required Widget Function(BuildContext context, Color background) builder,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (TvScope.of(context) || AppLayout.isCompact(context)) {
    return navigator.push<T>(_TaskPageRoute<T>(
      gate: gate,
      builder: (context) => Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Builder(
                builder: (context) => builder(context, AppColors.background),
              ),
            ),
          ),
        ),
      ),
    ));
  }
  return navigator.push<T>(_TaskPanelRoute<T>(
    gate: gate,
    builder: (context) => builder(context, AppColors.surfaceElevated),
    side: true,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierLabel: tr('Fermer'),
  ));
}

/// Ferme [route], et elle seule. `Navigator.pop` fermerait celle du dessus : une
/// autre fenêtre a pu s'ouvrir d'elle-même entre-temps (une mise à jour, une
/// notification).
void closeStorageRoute(NavigatorState navigator, Route<Object?>? route) {
  if (route == null || !route.isActive) return;
  if (route.isCurrent) {
    navigator.pop();
  } else {
    navigator.removeRoute(route);
  }
}

/// Le refus passe par [popDisposition] : c'est ce que lisent `maybePop`, le
/// geste de retour d'iOS, Échap, le voile et `TvBack`. Un `PopScope` de plus
/// serait un second décideur du Retour (gardé par
/// `no_parallel_focus_system_test`).
class _TaskPageRoute<T> extends MaterialPageRoute<T> {
  _TaskPageRoute({required this.gate, required super.builder});

  final StorageTaskGate gate;

  @override
  RoutePopDisposition get popDisposition =>
      gate.busy ? RoutePopDisposition.doNotPop : super.popDisposition;

  @override
  void onPopInvokedWithResult(bool didPop, T? result) {
    super.onPopInvokedWithResult(didPop, result);
    if (!didPop && gate.busy) gate.refuse();
  }
}

/// Voir [_TaskPageRoute] pour le refus.
class _TaskPanelRoute<T> extends PopupRoute<T> {
  _TaskPanelRoute({
    required this.gate,
    required this.builder,
    required this.side,
    required this.themes,
    required this.barrierLabel,
  });

  final StorageTaskGate gate;
  final WidgetBuilder builder;

  /// Un volet au bord droit, plutôt qu'une fenêtre au milieu.
  final bool side;
  final CapturedThemes themes;

  @override
  final String barrierLabel;

  static const double _sideWidth = 480;
  static const double _margin = 12;

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => Colors.black54;

  @override
  Duration get transitionDuration =>
      side ? AppMotion.emphasis : AppMotion.standard;

  @override
  Duration get reverseTransitionDuration => AppMotion.micro;

  @override
  RoutePopDisposition get popDisposition =>
      gate.busy ? RoutePopDisposition.doNotPop : super.popDisposition;

  @override
  void onPopInvokedWithResult(bool didPop, T? result) {
    super.onPopInvokedWithResult(didPop, result);
    if (!didPop && gate.busy) gate.refuse();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final content = themes.wrap(Builder(builder: builder));
    if (!side) return SafeArea(child: content);
    return SafeArea(
      minimum: const EdgeInsets.all(_margin),
      child: LayoutBuilder(
        builder: (context, constraints) => Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: math.min(_sideWidth, constraints.maxWidth),
            height: constraints.maxHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.6),
                    blurRadius: 40,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: Material(
                color: AppColors.surfaceElevated,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: AppColors.glassBorder),
                ),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: AppMotion.curve,
      reverseCurve: AppMotion.curve.flipped,
    );
    final faded = FadeTransition(opacity: curved, child: child);
    if (!side || AppMotion.reduced(context)) return faded;
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0.04, 0), end: Offset.zero)
          .animate(curved),
      child: faded,
    );
  }
}
