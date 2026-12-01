import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/locale_formats.dart';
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
import '../../../widgets/global/detail_info_table.dart'
    show kDetailStatusLabels;
import 'storage_poster.dart';
import 'storage_target.dart';
import 'storage_texts.dart';

/// La fiche en tête du détail : affiche, titre, années, durée, note, genres,
/// résumé, taille, ajout et emplacement.
///
/// Le titre, le résumé, la date et la durée viennent du gestionnaire de
/// stockage ; le fond, la note et les genres de la fiche que l'app sait déjà
/// charger ([media], nulle tant qu'elle n'est pas là ou si elle manque).
class StorageDetailHeader extends StatelessWidget {
  const StorageDetailHeader({
    super.key,
    required this.item,
    required this.size,
    required this.details,
    required this.media,
    required this.background,
  });

  final StorageItem item;

  /// Le poids du titre : la somme de ses saisons une fois le détail lu.
  final int size;
  final StorageDetails? details;
  final MediaDetails? media;

  /// Le fond où la fiche se pose : son image s'y fond.
  final Color background;

  static const double _posterWidth = 104;

  @override
  Widget build(BuildContext context) {
    final backdrop = backdropImageUrl(
      media?.backdropUrl,
      serverBaseUrl: context.read<ApiClient>().baseUrl,
    );
    final overview = _overview;
    final path = (details?.path ?? '').isNotEmpty ? details!.path : item.path;
    return Stack(
      children: [
        if (backdrop != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 220,
            child: _Backdrop(url: backdrop, background: background),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(24, backdrop == null ? 24 : 88, 24, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // La télécommande s'y arrête : sans cela, rien ne ramenait le
              // haut de la fiche à l'écran.
              StorageReadable(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StoragePoster(
                      url: item.posterUrl,
                      isShow: item.isShow,
                      width: _posterWidth,
                    ),
                    const SizedBox(width: 18),
                    Expanded(child: _identity()),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _Facts(item: item, size: size, details: details),
              if (_genres.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _genres.join(' · '),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                    height: 1.4,
                  ),
                ),
              ],
              if (overview.isNotEmpty) ...[
                const SizedBox(height: 14),
                StorageOverview(text: overview),
              ],
              if (path.isNotEmpty) ...[
                const SizedBox(height: 14),
                _Path(path: path),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _identity() {
    final meta = _meta;
    final sheet = media;
    final rated = sheet != null && sheet.hasRating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.isShow ? tr('Série') : tr('Film'),
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          child: Text(
            item.title,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.title2,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              height: 1.2,
            ),
          ),
        ),
        if (meta.isNotEmpty || rated) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (meta.isNotEmpty)
                Text(
                  meta.join(' · '),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                  ),
                ),
              if (sheet != null && rated) _Rating(value: sheet.voteAverage),
            ],
          ),
        ],
      ],
    );
  }

  String get _overview {
    final own = details?.overview ?? '';
    return own.isNotEmpty ? own : media?.overview ?? '';
  }

  List<String> get _genres => (media?.genres ?? const []).take(5).toList();

  /// « 2017 – 2020 », la durée d'un film, l'état d'une série.
  List<String> get _meta {
    final released = (details?.releaseDate ?? '').isNotEmpty
        ? details!.releaseDate
        : media?.releaseDate;
    final start = extractYear(released);
    final status = media?.status;
    final ended = status == 'Ended' || status == 'Canceled';
    final end = item.isShow && ended
        ? extractYear(media?.lastEpisodeToAir?.airDate)
        : null;
    final local = details?.durationSeconds ?? 0;
    final seconds =
        local > 0 ? local : media?.effectiveDurationSeconds ?? 0;
    final label = kDetailStatusLabels[status];
    return [
      if (start != null)
        end != null && end != start ? '$start – $end' : start,
      if (!item.isShow && seconds > 0) formatDuration(seconds),
      if (item.isShow && label != null) tr(label),
    ];
  }
}

/// Le fond de la fiche, fondu dans la page par un dégradé : ni flou ni masque
/// (ADR-0048, ADR-0086).
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.url, required this.background});

  final String url;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AppNetworkImage(
          url: url,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          placeholder: const SizedBox.expand(),
          errorWidget: const SizedBox.expand(),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                background.withValues(alpha: 0.45),
                background.withValues(alpha: 0.7),
                background,
              ],
              stops: const [0, 0.5, 1],
            ),
          ),
        ),
      ],
    );
  }
}

class _Rating extends StatelessWidget {
  const _Rating({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final text = LocaleFormats.decimal(value.toStringAsFixed(1));
    return Semantics(
      label: tr('Note : {0} sur 10', [text]),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(AppIcons.rating, size: 14, color: AppColors.rating),
          const SizedBox(width: 4),
          Text(
            text,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Ce qui décide d'une suppression : le poids, le nombre d'épisodes, l'ajout,
/// la dernière lecture.
class _Facts extends StatelessWidget {
  const _Facts({required this.item, required this.size, required this.details});

  final StorageItem item;
  final int size;
  final StorageDetails? details;

  @override
  Widget build(BuildContext context) {
    final added = item.addedAt;
    final played = item.lastPlayedAt;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _Fact(
          icon: Icons.storage_rounded,
          text: formatBytes(size),
          strong: true,
        ),
        if (item.isShow) _Fact(icon: Icons.layers_outlined, text: _episodes),
        if (item.isPlaying)
          _Fact(
            icon: Icons.play_circle_outline_rounded,
            text: storagePlayingText(item),
            color: AppColors.success,
          )
        else
          _Fact(
            icon: Icons.visibility_outlined,
            text: storageWatchedSentence(item),
            tooltip: played == null ? null : storageExactDate(played),
          ),
        if (added != null)
          _Fact(
            icon: Icons.event_available_outlined,
            text: tr('Ajouté le {0}', [LocaleFormats.mediumDate(added)]),
            tooltip: storageExactDate(added),
          ),
      ],
    );
  }

  /// « 3 saisons · 24 épisodes », ou les seuls épisodes tant que le détail
  /// n'est pas lu.
  String get _episodes {
    final seasons = details?.seasons ?? const <StorageSeason>[];
    if (seasons.isEmpty) return storageEpisodes(item.episodeCount);
    final count = seasons.fold<int>(0, (sum, s) => sum + s.episodeCount);
    final named = trPlural(seasons.length, '{0} saison', '{0} saisons');
    return '$named · ${storageEpisodes(count)}';
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.text,
    this.tooltip,
    this.color,
    this.strong = false,
  });

  final IconData icon;
  final String text;
  final String? tooltip;
  final Color? color;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final ink = color ??
        (strong ? AppColors.textPrimary : AppColors.textSecondary);
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.glassFill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: ink),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: ink,
                fontSize: AppType.subhead,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    final tooltip = this.tooltip;
    return tooltip == null ? pill : Tooltip(message: tooltip, child: pill);
  }
}

/// Le résumé, replié à quatre lignes quand il est long.
class StorageOverview extends StatefulWidget {
  const StorageOverview({super.key, required this.text});

  final String text;

  /// Au-delà, le résumé se replie : le seuil de MediaHub.
  static const int foldFrom = 280;

  @override
  State<StorageOverview> createState() => _StorageOverviewState();
}

class _StorageOverviewState extends State<StorageOverview> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final long = widget.text.length > StorageOverview.foldFrom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          maxLines: long && !_expanded ? 4 : null,
          overflow:
              long && !_expanded ? TextOverflow.ellipsis : TextOverflow.clip,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppType.body,
            height: 1.5,
          ),
        ),
        if (long) ...[
          const SizedBox(height: 4),
          StorageTarget(
            label: _expanded ? tr('Voir moins') : tr('Voir plus'),
            onTap: () => setState(() => _expanded = !_expanded),
            builder: (context, state) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                _expanded ? tr('Voir moins') : tr('Voir plus'),
                style: const TextStyle(
                  color: AppColors.accentMuted,
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Où le titre est rangé sur le disque du serveur.
class _Path extends StatelessWidget {
  const _Path({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(AppIcons.folder,
              size: 15,
              color: AppColors.textMuted,
              semanticLabel: tr('Emplacement')),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SelectableText(
            path,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: AppType.footnote,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
