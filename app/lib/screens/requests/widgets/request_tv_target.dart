import 'package:material_ui/material_ui.dart';

import '../../../tv/nav/tv_focusable.dart';
import '../../../tv/tv_mode.dart';

/// Une carte de l'onglet Demandes sous la télécommande : la carte entière est
/// la cible, avec l'anneau de focus des téléviseurs.
///
/// Ces cartes sont des `InkWell` de Material. Leur focus n'est qu'un voile de
/// couleur, qui ne se lit pas depuis un canapé : sur une Apple TV, on ne
/// savait pas quelle demande était visée. Hors téléviseur, la carte est rendue
/// telle quelle.
///
/// La carte rend son `InkWell` non focalisable sur un téléviseur
/// ([inkFocusable]) : sans cela, elle compterait pour deux arrêts.
class RequestTvTarget extends StatefulWidget {
  const RequestTvTarget({
    super.key,
    required this.onSelect,
    required this.borderRadius,
    required this.child,
    this.hasActions = false,
  });

  /// Le même rappel que le `onTap` de la carte.
  final VoidCallback onSelect;

  /// L'arrondi de la carte, que l'anneau épouse.
  final BorderRadius borderRadius;

  /// La carte porte des boutons à elle, sous un [RequestTvActions] : droite y
  /// entre, gauche en ressort.
  final bool hasActions;

  final Widget child;

  /// Faux sur un téléviseur, où la cible est la carte et non son `InkWell`.
  static bool inkFocusable(BuildContext context) => !TvScope.of(context);

  @override
  State<RequestTvTarget> createState() => _RequestTvTargetState();
}

class _RequestTvTargetState extends State<RequestTvTarget> {
  final FocusNode _card = FocusNode(debugLabel: 'request-card');

  @override
  void dispose() {
    _card.dispose();
    super.dispose();
  }

  /// Gauche et droite entre la carte et ses boutons, de gauche à droite.
  /// Haut et bas ne passent pas ici : ils vont d'une carte à l'autre, même
  /// depuis un bouton (voir [TvFocusable.childFocus]).
  bool _step(TraversalDirection direction) {
    if (direction != TraversalDirection.left &&
        direction != TraversalDirection.right) {
      return false;
    }
    final forward = direction == TraversalDirection.right;
    final actions = _card.descendants
        .where((node) => node.canRequestFocus && node.context != null)
        .toList()
      ..sort((a, b) => a.rect.left.compareTo(b.rect.left));
    final current = FocusManager.instance.primaryFocus;
    if (identical(current, _card)) {
      if (!forward || actions.isEmpty) return false;
      actions.first.requestFocus();
      return true;
    }
    final index = current == null ? -1 : actions.indexOf(current);
    if (index < 0) return false;
    if (forward) {
      if (index + 1 < actions.length) actions[index + 1].requestFocus();
    } else if (index > 0) {
      actions[index - 1].requestFocus();
    } else {
      _card.requestFocus();
    }
    // Arrêté au bord de la carte : la flèche ne file pas ailleurs.
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!TvScope.of(context)) return widget.child;
    return TvFocusable(
      focusNode: _card,
      onSelect: widget.onSelect,
      // Une carte de liste ne grossit pas : elle déborderait sur ses voisines.
      focusScale: 1.0,
      scrollAlignment: 0.3,
      borderRadius: widget.borderRadius,
      childFocus: widget.hasActions,
      onDirection: widget.hasActions ? _step : null,
      child: widget.child,
    );
  }
}

/// Les boutons d'une carte ([RequestTvTarget.hasActions]), hors du parcours
/// directionnel sur un téléviseur.
///
/// Haut depuis une demande tombait sur « Supprimer » de celle du dessus, puis
/// sur sa carte : deux appuis par demande. Les boutons ne s'atteignent plus
/// que par la droite depuis leur carte, comme les icônes d'une ligne
/// d'épisode (`EpisodeTile`).
class RequestTvActions extends StatelessWidget {
  const RequestTvActions({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        descendantsAreTraversable: !TvScope.of(context),
        child: child,
      );
}
