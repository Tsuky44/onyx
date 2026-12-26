import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tmdb_genres.dart';
import '../../l10n/tr.dart';
import '../../models/media.dart';
import '../../models/tonight_idea.dart';
import '../../providers/tonight_provider.dart';
import '../../services/notices/notices.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_type.dart';
import '../../tv/nav/tv_region.dart';
import '../../tv/tv_mode.dart';
import '../../utils/format.dart';
import '../../utils/poster_url.dart';
import '../../utils/responsive.dart';
import '../../widgets/global/app_network_image.dart';
import '../../widgets/global/hero/hero_actions.dart';

/// « Des idées pour ce soir », sous « Reprendre la lecture » : deux ou trois
/// titres que le compte n'a pas vus, et pourquoi ceux-là (ADR
/// 2026-12-25-fytroz-une-idee-pour-ce-soir). Rien sans idée.
///
/// Côte à côte sur un grand écran, qui en montre autant qu'il en tient ; à faire
/// glisser sur un téléphone.
class HomeTonightCard extends StatelessWidget {
  const HomeTonightCard({
    super.key,
    required this.onPlay,
    required this.onOpen,
  });

  final void Function(Media title) onPlay;
  final void Function(Media title) onOpen;

  static const double _gap = 16;

  /// En dessous, les deux petits boutons d'une carte ne tiennent plus.
  static const double _minWidth = 290;

  /// Au-delà, une idée seule laisserait un grand vide à sa droite.
  static const double _maxWidth = 640;

  @override
  Widget build(BuildContext context) {
    final tonight = Provider.of<TonightProvider?>(context);
    final ideas = tonight?.ideas ?? const <TonightIdea>[];
    if (tonight == null || ideas.isEmpty) return const SizedBox.shrink();

    final isTv = TvScope.of(context);
    final compact = AppLayout.isCompact(context);
    final pad = AppLayout.pagePadding(context);
    Widget card(TonightIdea idea) => _IdeaCard(
          // Le film change sur place : sans clé, l'affiche du précédent
          // resterait le temps que la sienne arrive.
          key: ValueKey('${idea.media.type.name}-${idea.media.id}'),
          idea: idea,
          tonight: tonight,
          isTv: isTv,
          onPlay: () => onPlay(idea.media),
          onOpen: () => onOpen(idea.media),
        );

    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Text(
              ideas.length == 1
                  ? tr('Une idée pour ce soir')
                  : tr('Des idées pour ce soir'),
              // Le titre d'une rangée de l'accueil (`MediaRow`).
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: isTv ? FontWeight.w700 : FontWeight.w600,
                    fontSize: isTv ? AppType.title1 : (compact ? 17 : 20),
                    letterSpacing: -0.3,
                  ),
            ),
          ),
          const SizedBox(height: 14),
          TvRegion.grid(
            id: 'home/tonight',
            child: LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth - 2 * pad;
                if (compact && ideas.length > 1) {
                  // Le bord de la carte suivante dépasse : on voit qu'il y en a
                  // d'autres.
                  final each = math.min(width * 0.88, 340.0);
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: _row([
                      for (final idea in ideas)
                        SizedBox(width: each, child: card(idea)),
                    ]),
                  );
                }
                final fits = ((width + _gap) / (_minWidth + _gap)).floor();
                final shown = ideas.take(fits.clamp(1, ideas.length)).toList();
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: shown.length * (_maxWidth + _gap) - _gap,
                    ),
                    child: _row([
                      for (final idea in shown) Expanded(child: card(idea)),
                    ]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Des cartes de la même hauteur, boutons alignés.
  Widget _row(List<Widget> cards) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, card) in cards.indexed) ...[
              if (index > 0) const SizedBox(width: _gap),
              card,
            ],
          ],
        ),
      );
}

class _IdeaCard extends StatelessWidget {
  const _IdeaCard({
    super.key,
    required this.idea,
    required this.tonight,
    required this.isTv,
    required this.onPlay,
    required this.onOpen,
  });

  final TonightIdea idea;
  final TonightProvider tonight;
  final bool isTv;
  final VoidCallback onPlay;
  final VoidCallback onOpen;

  /// « Autre idée » et « Déjà vu » : la carte change de titre sur place. Il n'y
  /// a quelque chose à dire que lorsqu'elle ne le peut pas.
  Future<void> _change(Future<bool> Function(TonightIdea) ask) async {
    try {
      if (!await ask(idea)) {
        Notices.confirm(
          tr('Plus d’autre idée ce soir'),
          tone: NoticeTone.info,
        );
      }
    } catch (e) {
      debugPrint('HomeTonightCard: idée suivante indisponible: $e');
      Notices.confirm(
        tr('Le serveur n’a pas répondu'),
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const posterWidth = 96.0;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Au téléviseur, seuls les boutons prennent le focus : une carte
        // large autour d'eux le leur disputerait.
        onTap: isTv ? null : onOpen,
        canRequestFocus: !isTv,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: AppNetworkImage(
                      url: cardPosterUrl(idea.media.posterUrl,
                          serverBaseUrl: tonight.apiClient.baseUrl),
                      width: posterWidth,
                      height: posterWidth * 3 / 2,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: _IdeaText(idea: idea)),
                ],
              ),
              const SizedBox(height: 16),
              HeroPlayButton(
                label: tr('Regarder'),
                isTv: isTv,
                onPressed: onPlay,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _SecondaryButton(
                      icon: AppIcons.refresh,
                      label: tr('Autre idée'),
                      onPressed: () => _change(tonight.next),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SecondaryButton(
                      icon: AppIcons.check,
                      label: tr('Déjà vu'),
                      onPressed: () => _change(tonight.markSeen),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IdeaText extends StatelessWidget {
  const _IdeaText({required this.idea});

  final TonightIdea idea;

  @override
  Widget build(BuildContext context) {
    final media = idea.media;
    final genre =
        idea.genreIds.map(tmdbGenreLabel).whereType<String>().firstOrNull;
    final facts = [
      extractYear(media.releaseDate),
      // Une série n'a pas de durée à annoncer pour la soirée.
      if (media.type == MediaType.movie) formatDuration(media.duration),
      genre,
    ].whereType<String>().where((fact) => fact.isNotEmpty).join('  ·  ');
    const quiet = TextStyle(
      color: AppColors.textSecondary,
      fontSize: AppType.subhead,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          media.type == MediaType.show ? tr('Série') : tr('Film'),
          style: quiet.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          media.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: AppType.title3,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            facts,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: quiet.copyWith(color: AppColors.textPrimary),
          ),
        ],
        if (idea.because.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            tr('Parce que vous avez regardé {0}', [idea.because]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: quiet,
          ),
        ],
      ],
    );
  }
}

/// « Autre idée » et « Déjà vu » : sous le bouton de lecture, plus discrets.
class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        // Un texte agrandi par le téléphone rétrécit plutôt que de se couper.
        label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
        style: AppTheme.focusRinged(
          OutlinedButton.styleFrom(
            backgroundColor: AppColors.surfaceHover,
            foregroundColor: AppColors.textPrimary,
            shape: const StadiumBorder(),
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          ),
          resting: BorderSide.none,
        ),
      );
}
