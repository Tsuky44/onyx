import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../tv/nav/tv_region.dart';
import '../../../utils/responsive.dart';
import 'requests_view_switch.dart';

/// L'en-tête de l'onglet Demandes, commun à ses deux vues : le titre, le
/// sélecteur « Découvrir / Mes demandes » et la recherche de la vue montrée.
///
/// Sur une ligne quand elle tient ([fitsOneLine]) ; sinon le titre, le
/// sélecteur et la recherche s'empilent, le sélecteur sur toute la largeur
/// d'un téléphone. L'écran épingle l'en-tête en haut de la page : empilé, il
/// le pose sans son titre ([showTitle]), qui part au défilement, sans quoi
/// l'en-tête mangerait le quart d'un téléphone.
class RequestsHeader extends StatelessWidget {
  const RequestsHeader({
    super.key,
    required this.view,
    required this.onViewChanged,
    required this.showViews,
    required this.inFlight,
    this.search,
    this.showTitle = true,
    this.viewsKey,
    this.entersPage = false,
  });

  /// La clé du sélecteur de vue. L'en-tête change de place dans l'arbre d'une
  /// vue à l'autre ; avec une clé globale, le sélecteur le suit : son curseur
  /// glisse au lieu de sauter, et sur un téléviseur le focus reste sur le
  /// segment qu'on vient de choisir au lieu de se perdre avec lui.
  final Key? viewsKey;

  /// Sur un téléviseur, dans le catalogue : tant qu'il est à l'écran, le
  /// sélecteur de vue est l'entrée de la page. Bas depuis la barre arrive sur
  /// « Découvrir », la vue montrée, et non sur une carte plus bas
  /// (`TvRegion.slide`, comme le bandeau de l'accueil).
  final bool entersPage;

  /// Faux : l'en-tête ne garde que le sélecteur et la recherche, et l'écran
  /// pose le titre ([titleOf]) au-dessus, dans ce qui défile.
  final bool showTitle;

  final RequestsView view;
  final ValueChanged<RequestsView> onViewChanged;

  /// Faux sur un serveur qui ne relaie pas les demandes du compte : il n'y a
  /// alors qu'une vue, et pas de sélecteur.
  final bool showViews;

  /// Les demandes encore en route, comptées sur « Mes demandes ».
  final int inFlight;

  /// Le champ de recherche de la vue montrée, null sur le bureau, où le champ
  /// de l'en-tête de la coquille le remplace (`HeaderPageSearch`).
  final Widget? search;

  /// En dessous, le titre, le sélecteur et la recherche ne tiennent plus sur
  /// une ligne.
  static const double _oneLineFrom = 820;

  /// L'en-tête tient sur une ligne dans [width].
  static bool fitsOneLine(double width) => width >= _oneLineFrom;

  /// Le titre de l'onglet, seul.
  static Widget titleOf(BuildContext context) => Text(
        tr('Demandes'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: AppLayout.isCompact(context) ? 26 : 32,
            ),
      );

  @override
  Widget build(BuildContext context) {
    final compact = AppLayout.isCompact(context);
    final title = titleOf(context);
    Widget views({bool expand = false}) {
      final views = RequestsViewSwitch(
        key: viewsKey,
        selected: view,
        onChanged: onViewChanged,
        inFlight: inFlight,
        expand: expand,
      );
      return entersPage ? TvRegion.slide(child: views) : views;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (fitsOneLine(constraints.maxWidth)) {
          return Row(
            children: [
              title,
              if (showViews) ...[const SizedBox(width: 24), views()],
              if (search case final search?) ...[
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
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showTitle) title,
            if (showViews) ...[
              if (showTitle) const SizedBox(height: 14),
              views(expand: compact),
            ],
            if (search case final search?) ...[
              if (showViews || showTitle) const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: search,
              ),
            ],
          ],
        );
      },
    );
  }
}
