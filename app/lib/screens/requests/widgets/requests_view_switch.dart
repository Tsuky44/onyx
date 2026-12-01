import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';

/// Les deux vues de l'onglet Demandes.
enum RequestsView { discover, mine }

/// « Découvrir » et « Mes demandes », côte à côte en tête de l'onglet.
///
/// « Mes demandes » était un bouton de texte au bout du titre, qui ouvrait un
/// autre écran : on ne savait pas qu'une demande avançait sans y aller. Les
/// deux vues sont maintenant deux segments du même sélecteur, et le second
/// porte le nombre de demandes encore en route ([inFlight]).
///
/// Le dessin est celui du sélecteur Tout / Films / Séries
/// (`RequestTypeSwitch`) : une seule pilule, des segments de même largeur et
/// un curseur qui glisse de l'un à l'autre. Le curseur est blanc, l'encre du
/// choix noire : c'est la vue de la page, plus appuyée qu'un filtre.
class RequestsViewSwitch extends StatelessWidget {
  const RequestsViewSwitch({
    super.key,
    required this.selected,
    required this.onChanged,
    this.inFlight = 0,
    this.expand = false,
  });

  final RequestsView selected;
  final ValueChanged<RequestsView> onChanged;

  /// Les demandes ni arrivées ni refusées ; 0 retire la pastille.
  final int inFlight;

  /// Sur téléphone, le sélecteur prend la largeur et ses segments la partagent.
  final bool expand;

  /// La largeur d'un segment hors téléphone : « Mes demandes » et sa pastille
  /// y tiennent.
  static const double segmentWidth = 156;
  static const double _inset = 3;

  @override
  Widget build(BuildContext context) {
    final height = AppLayout.isCompact(context) ? 44.0 : 38.0;
    final index = selected == RequestsView.discover ? 0 : 1;
    return Semantics(
      container: true,
      label: tr('Vue des demandes'),
      child: Container(
        padding: const EdgeInsets.all(_inset),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.border),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final segment = expand && constraints.hasBoundedWidth
                ? constraints.maxWidth / 2
                : segmentWidth;
            return SizedBox(
              width: segment * 2,
              height: height - _inset * 2,
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: AppMotion.move(context, AppMotion.standard),
                    curve: AppMotion.curve,
                    left: segment * index,
                    top: 0,
                    bottom: 0,
                    width: segment,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final (view, label, count) in [
                        (RequestsView.discover, tr('Découvrir'), 0),
                        (RequestsView.mine, tr('Mes demandes'), inFlight),
                      ])
                        SizedBox(
                          width: segment,
                          child: _ViewSegment(
                            label: label,
                            count: count,
                            selected: selected == view,
                            onTap: () {
                              if (selected != view) onChanged(view);
                            },
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ViewSegment extends StatefulWidget {
  const _ViewSegment({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ViewSegment> createState() => _ViewSegmentState();
}

class _ViewSegmentState extends State<_ViewSegment> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final count = widget.count;
    return Semantics(
      button: true,
      selected: selected,
      label: count > 0
          ? tr('{0}, {1} en cours', [widget.label, count])
          : widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: InkWell(
        onTap: widget.onTap,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        borderRadius: BorderRadius.circular(999),
        // Même anneau que les segments du type : sans lui, la télécommande ne
        // montrait pas lequel des deux était visé.
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: _focused ? AppColors.focus : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: AppMotion.fade(context, AppMotion.micro),
                    curve: AppMotion.curve,
                    // Le style se remplace en entier : la police de l'app
                    // doit y être, sans quoi le libellé prendrait celle du
                    // système.
                    style: DefaultTextStyle.of(context).style.copyWith(
                          color: selected
                              ? AppColors.background
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w700,
                          fontSize: AppType.subhead,
                        ),
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 7),
                  Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: const TextStyle(
                        color: AppColors.onAccent,
                        fontWeight: FontWeight.w800,
                        fontSize: AppType.caption,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
