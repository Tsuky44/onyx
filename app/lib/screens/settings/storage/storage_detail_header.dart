import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../models/storage_admin.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../utils/poster_url.dart';
import '../../../widgets/global/app_network_image.dart';
import '../widgets/settings_ui.dart' show formatWatchTime;
import 'storage_browser.dart';
import 'storage_detail_sections.dart' show kStorageDetailInset;
import 'storage_texts.dart';

/// L'image en tête de la fiche, le titre, et de quoi l'ouvrir dans le
/// catalogue.
class StorageDetailHero extends StatelessWidget {
  const StorageDetailHero({
    super.key,
    required this.item,
    required this.details,
    required this.media,
    required this.mediaPending,
    required this.background,
    required this.height,
    required this.onOpen,
  });

  final StorageItem item;
  final StorageDetails? details;

  /// La fiche du catalogue, pour son fond ; nulle tant qu'elle n'est pas là ou
  /// si elle manque.
  final MediaDetails? media;

  /// La fiche du catalogue arrive peut-être encore : l'affiche recadrée attend,
  /// pour ne pas passer d'une image à l'autre.
  final bool mediaPending;

  /// Le fond où la fiche se pose : son image s'y fond.
  final Color background;
  final double height;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scale =
        MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body;
    return SizedBox(
      // Un texte agrandi garde de l'image au-dessus de lui.
      height: math.max(height, 180 * scale),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _art(context),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  background.withValues(alpha: 0),
                  background.withValues(alpha: 0.7),
                  background,
                ],
                stops: const [0.3, 0.72, 1],
              ),
            ),
          ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                // Le bouton dit la même chose au clavier, à la télécommande et
                // au lecteur d'écran : l'image n'est que la grande cible.
                excludeFromSemantics: true,
                canRequestFocus: false,
                onTap: onOpen,
              ),
            ),
          ),
          Positioned(
            left: kStorageDetailInset,
            right: kStorageDetailInset,
            bottom: 6,
            child: LayoutBuilder(builder: (context, constraints) {
              // Côte à côte, un titre garde au moins la moitié de la ligne ;
              // sinon le bouton passe dessous.
              if (constraints.maxWidth < 340 * scale) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IgnorePointer(child: _identity()),
                    const SizedBox(height: 10),
                    _button(),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: IgnorePointer(child: _identity())),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: constraints.maxWidth / 2),
                    child: _button(),
                  ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _art(BuildContext context) {
    final backdrop = media?.backdropUrl ?? '';
    final source = backdrop.isNotEmpty
        ? backdrop
        : mediaPending
            ? null
            : item.posterUrl;
    return AppNetworkImage(
      url: backdropImageUrl(source,
          serverBaseUrl: context.read<ApiClient>().baseUrl),
      // Une affiche recadrée en large : le haut, où sont les visages.
      alignment:
          backdrop.isEmpty ? const Alignment(0, -0.5) : Alignment.topCenter,
      placeholder: const ColoredBox(color: AppColors.surfaceElevated),
      errorWidget: ColoredBox(
        color: AppColors.surfaceElevated,
        child: mediaPending
            ? null
            : Align(
                alignment: const Alignment(0, -0.5),
                child: Icon(
                  item.isShow ? AppIcons.series : AppIcons.movie,
                  size: 40,
                  color: AppColors.textMuted,
                ),
              ),
      ),
    );
  }

  Widget _identity() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.choiceTitle,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _meta,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppType.body,
            height: 1.3,
          ),
        ),
      ],
    );
  }

  Widget _button() => FilledButton(
        onPressed: onOpen,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                item.isShow ? tr('Ouvrir la série') : tr('Ouvrir le film'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(AppIcons.chevronRight, size: 14),
          ],
        ),
      );

  /// « Film · 2012 · 2 h 22 », « Série · 5 saisons · 94 épisodes ». Le détail,
  /// une fois lu, est plus frais que la ligne : une saison a pu partir.
  String get _meta {
    final details = this.details;
    if (item.isShow) {
      final read = details?.seasons ?? const <StorageSeason>[];
      final seasons =
          read.isEmpty ? item.seasonCount : read.where(_held).length;
      final episodes = read.isEmpty
          ? item.episodeCount
          : read.fold<int>(0, (sum, season) => sum + season.episodeCount);
      return [
        tr('Série'),
        if (seasons > 0) trPlural(seasons, '{0} saison', '{0} saisons'),
        storageEpisodes(episodes),
      ].join(' · ');
    }
    final year = extractYear((details?.releaseDate ?? '').isNotEmpty
        ? details!.releaseDate
        : item.releaseDate);
    final seconds = (details?.durationSeconds ?? 0) > 0
        ? details!.durationSeconds
        : item.durationSeconds;
    return [
      tr('Film'),
      if (year != null) year,
      if (seconds > 0) formatWatchTime(seconds),
    ].join(' · ');
  }

  static bool _held(StorageSeason season) => season.episodeCount > 0;
}

/// Ce que pèse le titre, et si c'est beaucoup : sa barre se mesure au plus lourd
/// des siens, un trait y marque la moyenne.
class StorageWeight extends StatelessWidget {
  const StorageWeight({
    super.key,
    required this.item,
    required this.size,
    required this.kind,
  });

  final StorageItem item;

  /// Le poids à cet instant, saisons supprimées déduites.
  final int size;
  final StorageKindWeight kind;

  @override
  Widget build(BuildContext context) {
    final added = item.addedAt;
    final compared = storageWeightText(size, kind);
    final most = math.max(kind.maxBytes, size);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          kStorageDetailInset, 14, kStorageDetailInset, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text(
                formatBytes(size),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.largeTitle,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1,
                  height: 1.2,
                ),
              ),
              if (compared.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(compared, style: _quiet),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: _WeightBar(
              fraction: most <= 0 ? 0 : size / most,
              average: most <= 0 || compared.isEmpty
                  ? null
                  : kind.averageBytes / most,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(
                compared.isEmpty ? '' : tr('Trait bleu : la moyenne'),
                style: _quiet,
              ),
              if (added != null)
                Tooltip(
                  message: storageExactDate(added),
                  child: Text(
                    tr('Ajouté {0}', [storageAgo(added)]),
                    style: _quiet,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static const _quiet = TextStyle(
    color: AppColors.textSecondary,
    fontSize: AppType.subhead,
    height: 1.4,
  );
}

class _WeightBar extends StatelessWidget {
  const _WeightBar({required this.fraction, required this.average});

  final double fraction;
  final double? average;

  static const double _height = 8;
  static const double _mark = 14;

  @override
  Widget build(BuildContext context) {
    final average = this.average;
    return SizedBox(
      height: _mark,
      child: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        return Stack(
          alignment: Alignment.centerLeft,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(_height / 2),
              child: LinearProgressIndicator(
                value: fraction.clamp(0.0, 1.0),
                minHeight: _height,
                color: AppColors.textPrimary,
                backgroundColor: AppColors.border,
              ),
            ),
            if (average != null)
              Positioned(
                left: (width * average.clamp(0.0, 1.0))
                    .clamp(0.0, math.max(0.0, width - 2)),
                child: const SizedBox(
                  width: 2,
                  height: _mark,
                  child: ColoredBox(color: AppColors.accent),
                ),
              ),
          ],
        );
      }),
    );
  }
}
