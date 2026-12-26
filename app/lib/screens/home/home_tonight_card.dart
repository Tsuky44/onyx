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
import '../../theme/app_motion.dart';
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
    Widget card(int place, TonightIdea idea) => _IdeaCard(
          // La carte est celle d'une place, pas d'un titre : elle reste là
          // pendant que l'idée change.
          key: ValueKey(place),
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
                      for (final (place, idea) in ideas.indexed)
                        SizedBox(width: each, child: card(place, idea)),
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
                      for (final (place, idea) in shown.indexed)
                        Expanded(child: card(place, idea)),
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

/// Ce que la personne vient de demander à une carte.
enum _Asked { another, seen }

class _IdeaCard extends StatefulWidget {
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

  @override
  State<_IdeaCard> createState() => _IdeaCardState();
}

class _IdeaCardState extends State<_IdeaCard> {
  _Asked? _asked;

  /// « Autre idée » et « Déjà vu » : la carte dit qu'elle cherche, puis change de
  /// titre sur place. Un second appui pendant ce temps ne compte pas : il
  /// écarterait un titre que personne n'a encore lu.
  Future<void> _change(
    _Asked asked,
    Future<bool> Function(TonightIdea) ask,
  ) async {
    if (widget.tonight.busy) return;
    setState(() => _asked = asked);
    try {
      if (!await ask(widget.idea)) {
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
    } finally {
      if (mounted) setState(() => _asked = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final idea = widget.idea;
    final asked = _asked;
    final searching = asked != null;
    final tonight = widget.tonight;
    // Une seule recherche à la fois : les petits boutons des autres cartes
    // s'effacent aussi. Aucun n'est désactivé, la télécommande y perdrait le
    // focus.
    final resting = tonight.busy ? _faded : 1.0;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Au téléviseur, seuls les boutons prennent le focus : une carte
        // large autour d'eux le leur disputerait.
        onTap: widget.isTv || searching ? null : widget.onOpen,
        canRequestFocus: !widget.isTv,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Les boutons restent, le titre change au-dessus d'eux : le focus
              // de la télécommande ne bouge pas.
              AnimatedSwitcher(
                duration: AppMotion.fade(context, AppMotion.reveal),
                switchInCurve: AppMotion.curve,
                switchOutCurve: AppMotion.curve,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: AppMotion.reduced(context)
                      ? child
                      : SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.08),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                ),
                child: _IdeaTitle(
                  // Sans clé, l'affiche du précédent resterait le temps que la
                  // nouvelle arrive.
                  key: ValueKey('${idea.media.type.name}-${idea.media.id}'),
                  idea: idea,
                  asked: asked,
                  serverBaseUrl: tonight.apiClient.baseUrl,
                ),
              ),
              const SizedBox(height: 16),
              AnimatedOpacity(
                opacity: searching ? _faded : 1,
                duration: AppMotion.fade(context),
                child: HeroPlayButton(
                  label: tr('Regarder'),
                  isTv: widget.isTv,
                  onPressed: () {
                    if (!searching) widget.onPlay();
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _SecondaryButton(
                      icon: AppIcons.refresh,
                      label: tr('Autre idée'),
                      working: asked == _Asked.another,
                      opacity: asked == _Asked.another ? 1 : resting,
                      onPressed: () => _change(_Asked.another, tonight.next),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SecondaryButton(
                      icon: AppIcons.check,
                      label: tr('Déjà vu'),
                      working: asked == _Asked.seen,
                      opacity: asked == _Asked.seen ? 1 : resting,
                      onPressed: () => _change(_Asked.seen, tonight.markSeen),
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

  static const double _faded = 0.4;
}

/// L'affiche et le texte d'une idée. Pendant une recherche, l'affiche s'assombrit
/// et le texte dit ce qui se passe, sans que la carte change de hauteur.
class _IdeaTitle extends StatelessWidget {
  const _IdeaTitle({
    super.key,
    required this.idea,
    required this.asked,
    required this.serverBaseUrl,
  });

  final TonightIdea idea;
  final _Asked? asked;
  final String serverBaseUrl;

  static const double _posterWidth = 96;

  @override
  Widget build(BuildContext context) {
    final searching = asked != null;
    final fade = AppMotion.fade(context);
    return Row(
      children: [
        AnimatedOpacity(
          opacity: searching ? 0.25 : 1,
          duration: fade,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AppNetworkImage(
              url: cardPosterUrl(idea.media.posterUrl,
                  serverBaseUrl: serverBaseUrl),
              width: _posterWidth,
              height: _posterWidth * 3 / 2,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              ExcludeSemantics(
                excluding: searching,
                child: AnimatedOpacity(
                  opacity: searching ? 0 : 1,
                  duration: fade,
                  child: _IdeaText(idea: idea),
                ),
              ),
              if (asked case final asked?)
                _Searching(
                    show: idea.media.type == MediaType.show, asked: asked),
            ],
          ),
        ),
      ],
    );
  }
}

/// « Recherche d’un autre film… », à la place du titre écarté.
class _Searching extends StatelessWidget {
  const _Searching({required this.show, required this.asked});

  final bool show;
  final _Asked asked;

  @override
  Widget build(BuildContext context) {
    final seen = asked == _Asked.seen;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.fade(context),
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              seen
                  ? tr('C’est noté')
                  : show
                      ? tr('Recherche d’une autre série…')
                      : tr('Recherche d’un autre film…'),
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: AppType.headline,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              seen
                  ? tr('Ajouté à vos titres vus. On vous en cherche un autre…')
                  : tr('D’après ce que vous regardez'),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.subhead,
              ),
            ),
          ],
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
    required this.working,
    required this.opacity,
    required this.onPressed,
  });

  final IconData icon;
  final String label;

  /// C'est lui qu'on vient de toucher : son icône tourne.
  final bool working;
  final double opacity;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: opacity,
        duration: AppMotion.fade(context),
        child: _button(),
      );

  Widget _button() => OutlinedButton.icon(
        onPressed: onPressed,
        icon: SizedBox.square(
          dimension: 20,
          child: working
              ? const Padding(
                  padding: EdgeInsets.all(2),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.textPrimary,
                  ),
                )
              : Icon(icon, size: 20),
        ),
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
