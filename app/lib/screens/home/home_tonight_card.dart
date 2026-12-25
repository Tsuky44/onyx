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

/// « Une idée pour ce soir », sous « Reprendre la lecture » : un film du
/// serveur que le compte n'a pas vu, et pourquoi celui-là (ADR
/// 2026-12-25-fytroz-une-idee-pour-ce-soir). Rien sans idée.
class HomeTonightCard extends StatelessWidget {
  const HomeTonightCard({
    super.key,
    required this.onPlay,
    required this.onOpen,
  });

  final void Function(Media film) onPlay;
  final void Function(Media film) onOpen;

  /// « Autre idée » et « Déjà vu » : la carte change de film sur place. Il n'y
  /// a quelque chose à dire que lorsqu'elle ne le peut pas.
  Future<void> _change(Future<bool> Function() ask) async {
    try {
      if (!await ask()) {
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
    final tonight = Provider.of<TonightProvider?>(context);
    final idea = tonight?.idea;
    if (tonight == null || idea == null) return const SizedBox.shrink();

    final isTv = TvScope.of(context);
    final compact = AppLayout.isCompact(context);
    final pad = AppLayout.pagePadding(context);
    final posterWidth = compact ? 96.0 : (isTv ? 168.0 : 150.0);
    final poster = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AppNetworkImage(
        url: cardPosterUrl(idea.media.posterUrl,
            serverBaseUrl: tonight.apiClient.baseUrl),
        width: posterWidth,
        height: posterWidth * 3 / 2,
      ),
    );
    final play = HeroPlayButton(
      label: tr('Regarder'),
      isTv: isTv,
      onPressed: () => onPlay(idea.media),
    );
    final other = _SecondaryButton(
      icon: AppIcons.refresh,
      label: tr('Autre idée'),
      onPressed: () => _change(tonight.next),
    );
    final seen = _SecondaryButton(
      icon: AppIcons.check,
      label: tr('Déjà vu'),
      onPressed: () => _change(tonight.markSeen),
    );
    final actions = TvRegion.rail(
      id: 'home/tonight',
      // Les trois ne tiennent pas sur la largeur d'un téléphone : à la file,
      // « Déjà vu » se retrouvait seul sur une deuxième ligne.
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                play,
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: other),
                    const SizedBox(width: 10),
                    Expanded(child: seen),
                  ],
                ),
              ],
            )
          : Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [play, other, seen],
            ),
    );
    final text = _IdeaText(idea: idea, compact: compact);

    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 32, pad, 0),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          // Au téléviseur, seuls les boutons prennent le focus : une carte
          // large autour d'eux le leur disputerait.
          onTap: isTv ? null : () => onOpen(idea.media),
          canRequestFocus: !isTv,
          child: Padding(
            padding: EdgeInsets.all(compact ? 14 : 22),
            child: compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          poster,
                          const SizedBox(width: 14),
                          Expanded(child: text),
                        ],
                      ),
                      const SizedBox(height: 14),
                      actions,
                    ],
                  )
                : Row(
                    children: [
                      poster,
                      const SizedBox(width: 28),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            text,
                            const SizedBox(height: 18),
                            actions,
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _IdeaText extends StatelessWidget {
  const _IdeaText({required this.idea, required this.compact});

  final TonightIdea idea;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final film = idea.media;
    final genre =
        idea.genreIds.map(tmdbGenreLabel).whereType<String>().firstOrNull;
    final facts = [
      extractYear(film.releaseDate),
      formatDuration(film.duration),
      genre,
    ].whereType<String>().where((fact) => fact.isNotEmpty).join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('Une idée pour ce soir'),
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          film.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: compact ? AppType.title3 : AppType.display,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            facts,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.body,
            ),
          ),
        ],
        if (idea.because.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            tr('Parce que vous avez regardé {0}', [idea.because]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.body,
            ),
          ),
        ],
      ],
    );
  }
}

/// « Autre idée » et « Déjà vu » : à côté du bouton de lecture, plus discrets.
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
        label: Text(label),
        style: AppTheme.focusRinged(
          OutlinedButton.styleFrom(
            backgroundColor: AppColors.surfaceHover,
            foregroundColor: AppColors.textPrimary,
            shape: const StadiumBorder(),
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ),
          resting: BorderSide.none,
        ),
      );
}
