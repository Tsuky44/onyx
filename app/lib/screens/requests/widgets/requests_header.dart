import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../utils/responsive.dart';
import 'requests_view_switch.dart';

/// L'en-tête de l'onglet Demandes, commun à ses deux vues : le titre, le
/// sélecteur « Découvrir / Mes demandes » et la recherche de la vue montrée.
///
/// Sur une ligne quand elle tient ; sinon le titre, le sélecteur et la
/// recherche s'empilent, le sélecteur sur toute la largeur d'un téléphone.
class RequestsHeader extends StatelessWidget {
  const RequestsHeader({
    super.key,
    required this.view,
    required this.onViewChanged,
    required this.showViews,
    required this.inFlight,
    required this.search,
  });

  final RequestsView view;
  final ValueChanged<RequestsView> onViewChanged;

  /// Faux sur un serveur qui ne relaie pas les demandes du compte : il n'y a
  /// alors qu'une vue, et pas de sélecteur.
  final bool showViews;

  /// Les demandes encore en route, comptées sur « Mes demandes ».
  final int inFlight;

  /// Le champ de recherche de la vue montrée.
  final Widget search;

  /// En dessous, le titre, le sélecteur et la recherche ne tiennent plus sur
  /// une ligne.
  static const double _oneLineFrom = 820;

  @override
  Widget build(BuildContext context) {
    final compact = AppLayout.isCompact(context);
    final title = Text(
      tr('Demandes'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.displaySmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: compact ? 26 : 32,
          ),
    );
    RequestsViewSwitch views({bool expand = false}) => RequestsViewSwitch(
          selected: view,
          onChanged: onViewChanged,
          inFlight: inFlight,
          expand: expand,
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _oneLineFrom) {
          return Row(
            children: [
              title,
              if (showViews) ...[const SizedBox(width: 24), views()],
              const SizedBox(width: 24),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: search,
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title,
            if (showViews) ...[
              const SizedBox(height: 14),
              views(expand: compact),
            ],
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: search,
            ),
          ],
        );
      },
    );
  }
}
