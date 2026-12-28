import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tmdb_genres.dart';
import '../../../l10n/tr.dart';
import '../../../models/media.dart';
import '../../../models/tonight_idea.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';

/// Ce que la personne vient de demander à une idée.
enum TonightAsk { another, seen }

/// Film ou série, le titre, ses repères et la raison de l'idée.
class TonightText extends StatelessWidget {
  const TonightText({
    super.key,
    required this.idea,
    required this.large,
    required this.arrives,
  });

  final TonightIdea idea;

  /// Le panneau d'un grand écran ; faux pour la carte d'un téléphone.
  final bool large;

  /// L'idée vient de remplacer une autre : ses lignes montent une à une.
  final bool arrives;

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
    final quiet = TextStyle(
      color: AppColors.textSecondary,
      fontSize: large ? AppType.callout : AppType.subhead,
    );
    final lines = [
      Text(
        media.type == MediaType.show ? tr('Série') : tr('Film'),
        style: quiet.copyWith(fontWeight: FontWeight.w600),
      ),
      Text(
        media.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: AppColors.textPrimary,
          fontSize: large ? AppType.largeTitle : AppType.choiceTitle,
          fontWeight: FontWeight.w700,
          height: 1.12,
          letterSpacing: -0.6,
        ),
      ),
      if (facts.isNotEmpty)
        Text(
          facts,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: quiet.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
      if (idea.because.isNotEmpty)
        Text(
          tr('Parce que vous avez regardé {0}', [idea.because]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: quiet,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (rank, line) in lines.indexed) ...[
          if (rank > 0) SizedBox(height: large ? 6 : 4),
          arrives ? _RisingLine(rank: rank, child: line) : line,
        ],
      ],
    );
  }
}

/// Une ligne qui monte à sa place, un peu après celle du dessus.
class _RisingLine extends StatelessWidget {
  const _RisingLine({required this.rank, required this.child});

  final int rank;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = AppMotion.stagger * rank;
    final total = AppMotion.reveal + delay;
    final still = AppMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.fade(context, total),
      curve: Interval(
        delay.inMilliseconds / total.inMilliseconds,
        1,
        curve: AppMotion.curve,
      ),
      child: child,
      builder: (context, shown, child) => Opacity(
        opacity: shown,
        child: Transform.translate(
          offset: Offset(0, still ? 0 : 16 * (1 - shown)),
          child: child,
        ),
      ),
    );
  }
}

/// « Recherche d’un autre film… », à la place du titre écarté.
class TonightSearching extends StatelessWidget {
  const TonightSearching({
    super.key,
    required this.show,
    required this.ask,
    required this.large,
  });

  final bool show;
  final TonightAsk ask;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final seen = ask == TonightAsk.seen;
    return Semantics(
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
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: large ? AppType.title2 : AppType.headline,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            seen
                ? tr('Ajouté à vos titres vus. On vous en cherche un autre…')
                : tr('D’après ce que vous regardez'),
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: large ? AppType.callout : AppType.subhead,
            ),
          ),
        ],
      ),
    );
  }
}

/// La coche de « Déjà vu », qui se dessine sur l'image.
class TonightSeenMark extends StatelessWidget {
  const TonightSeenMark({super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: AppMotion.move(context, AppMotion.reveal),
        curve: AppMotion.curve,
        builder: (context, drawn, _) => CustomPaint(
          size: const Size.square(76),
          painter: _SeenMarkPainter(drawn),
        ),
      );
}

class _SeenMarkPainter extends CustomPainter {
  const _SeenMarkPainter(this.drawn);

  final double drawn;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = AppColors.textPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Le rond d'abord, la coche ensuite.
    final ring = (drawn / 0.6).clamp(0.0, 1.0);
    canvas.drawArc((Offset.zero & size).deflate(2), -math.pi / 2,
        2 * math.pi * ring, false, stroke);
    final tick = ((drawn - 0.45) / 0.55).clamp(0.0, 1.0);
    if (tick == 0) return;
    final path = Path()
      ..moveTo(size.width * 0.31, size.height * 0.52)
      ..lineTo(size.width * 0.45, size.height * 0.66)
      ..lineTo(size.width * 0.70, size.height * 0.37);
    final line = path.computeMetrics().first;
    canvas.drawPath(line.extractPath(0, line.length * tick), stroke);
  }

  @override
  bool shouldRepaint(_SeenMarkPainter oldDelegate) =>
      oldDelegate.drawn != drawn;
}
