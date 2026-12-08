import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/watch_list.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/app_network_image.dart';

/// Ce que l'assistant recommande : des titres vérifiés dans le catalogue, du
/// plus recommandé au moins recommandé, chacun disant si le serveur l'a (ADR
/// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).
///
/// En affiches (ADR 2026-12-08-fytroz-l-assistant-prend-tout-l-ecran) : une
/// grille de grandes affiches sur grand écran, une rangée qui défile sur
/// téléphone.
///
/// Toucher un titre l'ouvre : sa fiche s'il est sur le serveur, sa fiche de
/// demande sinon. Rien n'est demandé d'ici.
class RecommendResults extends StatelessWidget {
  const RecommendResults({
    super.key,
    required this.answer,
    required this.canRequest,
    required this.onOpen,
  });

  final RecommendationAnswer answer;

  /// Le compte peut demander un titre : sans cela, ce que le serveur n'a pas
  /// se lit mais ne s'ouvre pas.
  final bool canRequest;

  /// Le contexte est celui de l'affiche touchée.
  final void Function(BuildContext context, ListAssistantTitle title) onOpen;

  /// En dessous de cette largeur, les affiches défilent en une rangée.
  static const double gridFrom = 600;

  /// La largeur visée d'une affiche de la grille : six sur toute la largeur
  /// de l'assistant plein écran.
  static const double _gridTarget = 200;
  static const double _gap = 20;

  /// La largeur d'une affiche de la rangée du téléphone.
  static const double _rowWidth = 132;

  String _summary() {
    final total = answer.titles.length;
    final onServer = answer.titles.where((t) => t.isOnServer).length;
    return [
      trPlural(total, '{0} titre', '{0} titres'),
      if (answer.serverOnly)
        tr('tous sur le serveur')
      else
        tr('{0} sur le serveur, {1} à demander', [onServer, total - onServer]),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    // Sans titre, la conversation dit elle-même pourquoi : pas de carte vide.
    if (answer.titles.isEmpty) return const SizedBox.shrink();
    final notes = [
      _summary(),
      if (answer.serverOnly && answer.notOnServer > 0)
        trPlural(
          answer.notOnServer,
          '{0} autre idée écartée : le serveur ne l’a pas.',
          '{0} autres idées écartées : le serveur ne les a pas.',
        ),
      if (answer.alreadySeen > 0)
        trPlural(
          answer.alreadySeen,
          '{0} titre écarté : tu l’as déjà vu.',
          '{0} titres écartés : tu les as déjà vus.',
        ),
      if (answer.unresolved > 0)
        trPlural(
          answer.unresolved,
          '{0} titre cité n’a pas été retrouvé dans le catalogue.',
          '{0} titres cités n’ont pas été retrouvés dans le catalogue.',
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final grid = constraints.maxWidth >= gridFrom;
        return Column(
          crossAxisAlignment:
              grid ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            if (grid) _grid(constraints.maxWidth) else _row(context),
            const SizedBox(height: 14),
            for (final (index, note) in notes.indexed)
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 4),
                child: Text(
                  note,
                  textAlign: grid ? TextAlign.center : TextAlign.start,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: index == 0
                        ? AppColors.textSecondary
                        : AppColors.textMuted,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _grid(double width) {
    final columns = ((width + _gap) / (_gridTarget + _gap)).floor().clamp(3, 6);
    final cardWidth = (width - _gap * (columns - 1)) / columns;
    return Wrap(
      spacing: _gap,
      runSpacing: 24,
      children: [
        for (final title in answer.titles)
          SizedBox(width: cardWidth, child: _card(title, cardWidth)),
      ],
    );
  }

  Widget _row(BuildContext context) {
    return SizedBox(
      // L'affiche et ses deux lignes : la rangée a une hauteur fixe.
      height: _rowWidth * 1.5 + 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        scrollCacheExtent: AppLayout.imageCacheExtent(context),
        itemCount: answer.titles.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) => SizedBox(
          width: _rowWidth,
          child: _card(answer.titles[index], _rowWidth),
        ),
      ),
    );
  }

  Widget _card(ListAssistantTitle title, double width) => _PosterCard(
        title: title,
        width: width,
        canRequest: canRequest,
        onOpen: title.isOnServer || canRequest ? onOpen : null,
      );
}

class _PosterCard extends StatelessWidget {
  const _PosterCard({
    required this.title,
    required this.width,
    required this.canRequest,
    required this.onOpen,
  });

  final ListAssistantTitle title;
  final double width;
  final bool canRequest;

  /// Null quand le titre ne s'ouvre nulle part : absent du serveur, pour un
  /// compte qui ne peut rien demander.
  final void Function(BuildContext context, ListAssistantTitle title)? onOpen;

  @override
  Widget build(BuildContext context) {
    final kind =
        title.mediaType == WatchListMediaType.show ? tr('Série') : tr('Film');
    final year = title.year;
    final open = onOpen;
    // Le titre est écrit sous l'affiche : l'affiche absente reste muette.
    const blank = ColoredBox(color: AppColors.surfaceHover);
    return Semantics(
      button: open != null,
      child: InkWell(
        onTap: open == null ? null : () => open(context, title),
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x73000000),
                      blurRadius: 30,
                      offset: Offset(0, 14),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (title.posterPath == null)
                        blank
                      else
                        AppNetworkImage(
                          url: width > 160
                              ? title.largePosterUrl
                              : title.posterUrl,
                          fit: BoxFit.cover,
                          decodeWidth: width,
                          placeholder: blank,
                          errorWidget: blank,
                        ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: _Badge(title: title, canRequest: canRequest),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              title.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.body,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              year == null ? kind : '$year · $kind',
              maxLines: 1,
              style: const TextStyle(
                fontSize: AppType.footnote,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ce que le serveur a de ce titre : à regarder tout de suite, à demander,
/// ou seulement absent pour qui ne peut rien demander.
class _Badge extends StatelessWidget {
  const _Badge({required this.title, required this.canRequest});

  final ListAssistantTitle title;
  final bool canRequest;

  @override
  Widget build(BuildContext context) {
    final (label, color) = title.isOnServer
        ? (tr('Sur le serveur'), AppColors.success)
        : canRequest
            ? (tr('À demander'), AppColors.warning)
            : (tr('Pas sur le serveur'), AppColors.textSecondary);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.posterTag,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppType.caption,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
