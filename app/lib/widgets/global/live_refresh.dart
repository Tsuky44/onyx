import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../utils/on_screen.dart';

/// Relit quelque chose à pas régulier tant qu'on regarde [child] et que
/// [active] le demande.
///
/// Une demande en route avance chez le compagnon sans prévenir l'app : l'écran
/// qui la montre doit la relire, sinon son parcours date de l'ouverture. La
/// minuterie ne tourne que vue ([OnScreenState]) ; au retour sur l'écran, la
/// relecture part tout de suite au lieu d'attendre un pas.
///
/// [onRefresh] relit sans rien effacer : un échec laisse l'écran tel qu'il
/// est, et le pas suivant réessaie.
class LiveRefresh extends StatefulWidget {
  const LiveRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.active = true,
    this.onReturn = false,
    this.interval = const Duration(seconds: 5),
  });

  final Future<void> Function() onRefresh;

  /// Faux : rien à suivre, la minuterie s'arrête.
  final bool active;

  /// Vrai : le retour sur l'écran relit même quand [active] est faux. Une
  /// liste où rien n'est en route a pu changer pendant qu'on regardait
  /// ailleurs, et rien d'autre ne la relirait.
  final bool onReturn;
  final Duration interval;
  final Widget child;

  @override
  State<LiveRefresh> createState() => _LiveRefreshState();
}

class _LiveRefreshState extends State<LiveRefresh>
    with OnScreenState<LiveRefresh> {
  Timer? _timer;
  bool _busy = false;

  /// L'écran a déjà été vu : son retour mérite une relecture immédiate, pas
  /// sa première apparition, où il vient de charger.
  bool _seen = false;

  @override
  void didChangeOnScreen(bool onScreen) {
    if (onScreen && _seen && (widget.active || widget.onReturn)) {
      unawaited(_tick());
    }
    if (onScreen) _seen = true;
    _sync();
  }

  @override
  void didUpdateWidget(LiveRefresh oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.interval != widget.interval) {
      _timer?.cancel();
      _timer = null;
    }
    _sync();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Démarre ou arrête la minuterie selon qu'on regarde et qu'il y a à
  /// suivre.
  void _sync() {
    final wanted = isOnScreen && widget.active;
    if (wanted == (_timer != null)) return;
    _timer?.cancel();
    _timer = wanted ? Timer.periodic(widget.interval, (_) => _tick()) : null;
  }

  Future<void> _tick() async {
    // Une relecture lente ne s'empile pas sur la suivante.
    if (_busy) return;
    _busy = true;
    try {
      await widget.onRefresh();
    } catch (error) {
      // L'écran garde ce qu'il montre : le pas suivant réessaie.
      debugPrint('LiveRefresh: relecture ratée ($error)');
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
