import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/list_assistant.dart';
import '../../../models/watch_list.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/app_network_image.dart';

/// Ce que l'assistant recommande : des titres vérifiés dans le catalogue, du
/// plus recommandé au moins recommandé, chacun disant si le serveur l'a (ADR
/// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).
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

  /// Le contexte est celui de la rangée touchée.
  final void Function(BuildContext context, ListAssistantTitle title) onOpen;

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
    // Sans titre, le panneau dit lui-même pourquoi : pas de carte vide.
    if (answer.titles.isEmpty) return const SizedBox.shrink();
    final notes = [
      _summary(),
      if (answer.serverOnly && answer.notOnServer > 0)
        trPlural(
          answer.notOnServer,
          '{0} autre idée écartée : le serveur ne l’a pas.',
          '{0} autres idées écartées : le serveur ne les a pas.',
        ),
      if (answer.unresolved > 0)
        trPlural(
          answer.unresolved,
          '{0} titre cité n’a pas été retrouvé dans le catalogue.',
          '{0} titres cités n’ont pas été retrouvés dans le catalogue.',
        ),
    ];
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.glassBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          for (final title in answer.titles)
            _TitleRow(
              title: title,
              canRequest: canRequest,
              onOpen: title.isOnServer || canRequest ? onOpen : null,
            ),
          Container(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, note) in notes.indexed)
                  Padding(
                    padding: EdgeInsets.only(top: index == 0 ? 0 : 4),
                    child: Text(
                      note,
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: index == 0
                            ? AppColors.textSecondary
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({
    required this.title,
    required this.canRequest,
    required this.onOpen,
  });

  final ListAssistantTitle title;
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
    return Semantics(
      button: open != null,
      child: InkWell(
        onTap: open == null ? null : () => open(context, title),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              _MiniPoster(url: title.posterUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      year == null ? kind : '$year · $kind',
                      style: const TextStyle(
                        fontSize: AppType.footnote,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _Badge(title: title, canRequest: canRequest),
              if (open != null) ...[
                const SizedBox(width: 6),
                const Icon(AppIcons.chevronRight,
                    size: 14, color: AppColors.textMuted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniPoster extends StatelessWidget {
  const _MiniPoster({required this.url});

  final String? url;

  static const double _width = 34;

  @override
  Widget build(BuildContext context) {
    const blank = ColoredBox(color: AppColors.surfaceHover);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: _width,
        height: _width * 1.5,
        child: url == null
            ? blank
            : AppNetworkImage(
                url: url,
                fit: BoxFit.cover,
                decodeWidth: _width,
                placeholder: blank,
                errorWidget: blank,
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
            : (tr('Pas sur le serveur'), AppColors.textMuted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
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
