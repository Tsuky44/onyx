import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/adaptive_panel.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';
import '../../requests/widgets/request_search_field.dart';

/// Ce qu'un panneau de titres garde : tout, les films ou les séries.
enum TitlePickKind {
  all,
  movies,
  shows;

  bool keeps({required bool isShow}) => switch (this) {
        all => true,
        movies => !isShow,
        shows => isShow,
      };
}

/// Le cadre d'un panneau où l'on cherche des titres pour les ajouter quelque
/// part sans quitter sa page : un nom, un champ, un filtre, les lignes
/// trouvées, et « Terminé ». Une liste et la page d'un enfant ont le même ;
/// chacune garde ses lignes et ce qu'un appui y fait.
///
/// À ouvrir par [showTitlePickPanel].
class TitlePickPanel extends StatelessWidget {
  const TitlePickPanel({
    super.key,
    required this.title,
    required this.query,
    required this.onQueryChanged,
    required this.kind,
    required this.onKindChanged,
    required this.rows,
    required this.status,
    this.filters = const [],
  });

  final String title;

  /// Le texte cherché ; celui qui héberge le panneau le garde.
  final TextEditingController query;
  final VoidCallback onQueryChanged;
  final TitlePickKind kind;
  final ValueChanged<TitlePickKind> onKindChanged;

  /// D'autres choix, à la suite du filtre.
  final List<Widget> filters;

  /// Les titres trouvés. Vide : le panneau le dit.
  final List<Widget> rows;

  /// Ce qui est fait, à gauche de « Terminé ».
  final String status;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppType.headline,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: RequestSearchField(
            controller: query,
            hint: tr('Rechercher un film ou une série'),
            onChanged: onQueryChanged,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (value, label) in [
                (TitlePickKind.all, tr('Tout')),
                (TitlePickKind.movies, tr('Films')),
                (TitlePickKind.shows, tr('Séries')),
              ])
                OnyxCapsuleButton(
                  label: label,
                  selected: kind == value,
                  onPressed: () => onKindChanged(value),
                ),
              ...filters,
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        Flexible(
          child: rows.isEmpty
              ? _Nothing(searching: query.text.trim().isNotEmpty)
              : ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: rows,
                ),
        ),
        const Divider(height: 1, color: AppColors.border),
        Padding(
          padding: EdgeInsets.fromLTRB(
              18, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  status,
                  style: const TextStyle(
                    fontSize: AppType.footnote,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              OnyxCapsuleButton(
                label: tr('Terminé'),
                primary: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ],
    );

    // Le panneau garde une hauteur lisible quel que soit le nombre de
    // résultats ; la feuille du téléphone monte avec le clavier.
    final screen = MediaQuery.sizeOf(context).height;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(
          bottom: AdaptivePanelScope.isPanel(context) ? 0 : insets),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.max(
              280,
              AdaptivePanelScope.isPanel(context)
                  ? math.min(600, screen * 0.8)
                  : screen * 0.85 - insets),
        ),
        child: Material(type: MaterialType.transparency, child: content),
      ),
    );
  }
}

/// Le nom d'un groupe de lignes du panneau.
class TitlePickHeading extends StatelessWidget {
  const TitlePickHeading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
      );
}

/// Ouvre un [TitlePickPanel] : collé au bouton [anchor] sur grand écran, en
/// feuille du bas sur téléphone (ADR-0131).
Future<void> showTitlePickPanel(
  BuildContext context, {
  required WidgetBuilder builder,
  BuildContext? anchor,
}) =>
    showAdaptivePanel<void>(
      context,
      anchor: anchor,
      width: 440,
      estimatedHeight: 600,
      sheetColor: AppColors.surfaceElevated,
      dragHandle: true,
      builder: builder,
    );

class _Nothing extends StatelessWidget {
  const _Nothing({required this.searching});

  final bool searching;

  @override
  Widget build(BuildContext context) {
    final compact = AppLayout.isCompact(context);
    return Padding(
      padding:
          EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 28 : 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(AppIcons.search, size: 28, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(
            searching
                ? tr('Aucun titre ne correspond à cette recherche.')
                : tr('Cherche un film ou une série pour l’ajouter.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppType.subhead,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
