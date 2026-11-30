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

  @override
  Widget build(BuildContext context) {
    final height = AppLayout.isCompact(context) ? 44.0 : 40.0;
    Widget segment(RequestsView view, String label, {int count = 0}) {
      final child = _ViewSegment(
        label: label,
        count: count,
        selected: selected == view,
        onTap: () {
          if (selected != view) onChanged(view);
        },
      );
      return expand ? Expanded(child: child) : child;
    }

    return Semantics(
      container: true,
      label: tr('Vue des demandes'),
      child: Container(
        height: height,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          children: [
            segment(RequestsView.discover, tr('Découvrir')),
            const SizedBox(width: 2),
            segment(RequestsView.mine, tr('Mes demandes'), count: inFlight),
          ],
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
    final ink = selected ? AppColors.background : AppColors.textSecondary;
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
        child: AnimatedContainer(
          duration: AppMotion.fade(context, AppMotion.micro),
          curve: AppMotion.curve,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: selected ? AppColors.textPrimary : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            // Même anneau que les autres segments de l'app : sans lui, la
            // télécommande ne montrait pas lequel des deux était visé.
            border: Border.all(
              color: _focused ? AppColors.focus : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.body,
                  ),
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 8),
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
    );
  }
}
