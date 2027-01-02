import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../utils/poster_url.dart';
import '../../../widgets/global/app_network_image.dart';
import 'storage_browser.dart';
import 'storage_target.dart';

/// Le disque d'un coup d'œil : les séries, les films et la place libre, chacun
/// large comme ce qu'il pèse.
///
/// Les deux premiers sont les onglets de la page, habillés des affiches les
/// plus lourdes de leur type : le poids d'un type est la raison de l'ouvrir, le
/// lire et le choisir se font du même geste. Chez un serveur qui ne dit pas sa
/// place libre, ils se partagent seuls la largeur.
class StorageDiskBar extends StatelessWidget {
  const StorageDiskBar({
    super.key,
    required this.browser,
    this.compact = false,
  });

  final StorageBrowser browser;

  /// Un téléphone : la place libre passe sur une ligne, sous les deux onglets.
  final bool compact;

  static const double _gap = 6;
  static const double _radius = 14;

  /// En millièmes : un type presque vide garde la place de son nom.
  static const int _minShare = 170;
  static const int _minShareCompact = 360;

  @override
  Widget build(BuildContext context) {
    final space = browser.space;
    final shows = browser.kind(shows: true);
    final movies = browser.kind(shows: false);
    final beside = compact ? null : space;
    final total = math.max(
        1, shows.bytes + movies.bytes + (beside == null ? 0 : beside.freeBytes));
    final floor = compact ? _minShareCompact : _minShare;
    // En millièmes : un poids en octets déborde d'un flex sur le web.
    int share(int bytes) => math.max(floor, bytes * 1000 ~/ total);
    final scale = math.max(
        1.0, MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body);

    final segments = SizedBox(
      height: (compact ? 68 : 76) * scale,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final kind in [shows, movies]) ...[
            if (!kind.isShow) const SizedBox(width: _gap),
            Expanded(
              flex: share(kind.bytes),
              child: StorageKindSegment(
                kind: kind,
                selected: browser.shows == kind.isShow,
                compact: compact,
                onTap: () => browser.showShows(kind.isShow),
              ),
            ),
          ],
          if (beside != null) ...[
            const SizedBox(width: _gap),
            Expanded(
              flex: share(beside.freeBytes),
              child: _FreeSpace(space: beside),
            ),
          ],
        ],
      ),
    );
    if (!compact || space == null) return segments;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        segments,
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 0),
          child: MergeSemantics(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(
                  tr('{0} libres', [formatBytes(space.freeBytes)]),
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  tr('sur {0}', [formatBytes(space.totalBytes)]),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Un type, ce qu'il pèse et ses affiches ; le toucher l'ouvre.
class StorageKindSegment extends StatelessWidget {
  const StorageKindSegment({
    super.key,
    required this.kind,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final StorageKindWeight kind;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = kind.isShow ? tr('Séries') : tr('Films');
    final size = formatBytes(kind.bytes);
    final count = kind.isShow
        ? trPlural(kind.count, '{0} série', '{0} séries')
        : trPlural(kind.count, '{0} film', '{0} films');
    final radius = BorderRadius.circular(StorageDiskBar._radius);
    return StorageTarget(
      label: name,
      value: '$size, $count',
      selected: selected,
      onTap: onTap,
      borderRadius: radius,
      builder: (context, state) => AnimatedContainer(
        duration: AppMotion.fade(context, AppMotion.micro),
        curve: AppMotion.curve,
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: selected ? AppColors.textPrimary : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: AppColors.surface),
              _PosterStrip(items: kind.heaviest),
              // Le texte se lit sur n'importe quelle affiche ; elles
              // n'apparaissent qu'au-delà.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.background.withValues(alpha: 0.94),
                      AppColors.background.withValues(alpha: 0.72),
                      AppColors.background.withValues(alpha: 0.12),
                    ],
                    stops: compact ? const [0, 0.5, 1] : const [0, 0.24, 1],
                  ),
                ),
              ),
              // Un voile plutôt qu'une opacité : celui qui n'est pas ouvert
              // s'efface sans calque de plus.
              AnimatedContainer(
                duration: AppMotion.fade(context, AppMotion.micro),
                curve: AppMotion.curve,
                color: AppColors.surface.withValues(
                  alpha: selected
                      ? 0
                      : state.hovered
                          ? 0.45
                          : 0.7,
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 20),
                child: Row(
                  children: [
                    if (!compact) ...[
                      Icon(
                        kind.isShow ? AppIcons.series : AppIcons.movie,
                        size: 18,
                        color: AppColors.textPrimary,
                      ),
                      const SizedBox(width: 16),
                    ],
                    Expanded(
                      child: _Figures(
                        size: size,
                        caption: compact ? count : '$name · ${kind.count}',
                        lit: selected,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Figures extends StatelessWidget {
  const _Figures({required this.size, required this.caption, this.lit = true});

  final String size;
  final String caption;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            size,
            maxLines: 1,
            style: TextStyle(
              color: lit ? AppColors.textPrimary : AppColors.textSecondary,
              fontSize: AppType.title3,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              height: 1.2,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: lit ? AppColors.textPrimary : AppColors.textSecondary,
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Les affiches les plus lourdes, en tranches côte à côte : autant qu'il en
/// tient.
class _PosterStrip extends StatelessWidget {
  const _PosterStrip({required this.items});

  final List<StorageItem> items;

  static const double _slice = 58;

  @override
  Widget build(BuildContext context) {
    final base = context.read<ApiClient>().baseUrl;
    final urls = [
      for (final item in items)
        if ((item.posterUrl ?? '').isNotEmpty)
          cardPosterUrl(item.posterUrl, serverBaseUrl: base),
    ];
    if (urls.isEmpty) return const SizedBox.expand();
    return ExcludeSemantics(
      child: LayoutBuilder(builder: (context, constraints) {
        final shown =
            (constraints.maxWidth / _slice).ceil().clamp(1, urls.length);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final url in urls.take(shown))
              Expanded(
                child: AppNetworkImage(
                  url: url,
                  decodeWidth: _slice,
                  alignment: const Alignment(0, -0.4),
                  placeholder: const SizedBox.expand(),
                  errorWidget: const SizedBox.expand(),
                ),
              ),
          ],
        );
      }),
    );
  }
}

/// La place qui reste, en pointillé : du vide, pas un troisième onglet.
class _FreeSpace extends StatelessWidget {
  const _FreeSpace({required this.space});

  final StorageSpace space;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: CustomPaint(
        painter: const _DashedFrame(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              const Icon(Icons.storage_rounded,
                  size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 16),
              Expanded(
                child: _Figures(
                  size: tr('{0} libres', [formatBytes(space.freeBytes)]),
                  caption:
                      tr('sur {0} de disque', [formatBytes(space.totalBytes)]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedFrame extends CustomPainter {
  const _DashedFrame();

  static const double _dash = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = Path()
      ..addRRect(RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(0.5),
        const Radius.circular(StorageDiskBar._radius),
      ));
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppColors.textMuted.withValues(alpha: 0.7);
    for (final edge in frame.computeMetrics()) {
      for (var at = 0.0; at < edge.length; at += _dash * 2) {
        canvas.drawPath(
            edge.extractPath(at, math.min(at + _dash, edge.length)), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedFrame oldDelegate) => false;
}
