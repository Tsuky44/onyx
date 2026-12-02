import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import 'storage_browser.dart';
import 'storage_target.dart';

/// Ce que pèse la bibliothèque, et de quoi ce poids est fait : le total, la
/// barre de répartition, et une tuile par type.
///
/// Les tuiles sont les onglets Films / Séries : le poids d'un type est la
/// raison de l'ouvrir, le lire et le choisir se font du même geste.
class StorageBalance extends StatelessWidget {
  const StorageBalance({super.key, required this.browser});

  final StorageBrowser browser;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                formatBytes(browser.totalBytes),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.display,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                  height: 1.2,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  tr('Sur le disque'),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.body,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: _Split(
            movies: browser.moviesBytes,
            shows: browser.showsBytes,
            showsOpen: browser.shows,
          ),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: StorageKindTab(
                icon: Icons.movie_outlined,
                name: tr('Films'),
                bytes: browser.moviesBytes,
                total: browser.totalBytes,
                count: trPlural(browser.moviesCount, '{0} film', '{0} films'),
                selected: !browser.shows,
                onTap: () => browser.showShows(false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StorageKindTab(
                icon: Icons.tv_rounded,
                name: tr('Séries'),
                bytes: browser.showsBytes,
                total: browser.totalBytes,
                count: trPlural(browser.showsCount, '{0} série', '{0} séries'),
                selected: browser.shows,
                onTap: () => browser.showShows(true),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// La barre de répartition. Le type ouvert y est blanc, l'autre en retrait :
/// l'œil fait le lien avec la tuile éclairée dessous, sans légende.
class _Split extends StatelessWidget {
  const _Split({
    required this.movies,
    required this.shows,
    required this.showsOpen,
  });

  final int movies;
  final int shows;
  final bool showsOpen;

  static const double _height = 8;

  @override
  Widget build(BuildContext context) {
    final total = movies + shows;
    return ClipRRect(
      borderRadius: BorderRadius.circular(_height / 2),
      child: SizedBox(
        height: _height,
        child: total <= 0
            ? const ColoredBox(color: AppColors.surfaceHover)
            : Row(
                children: [
                  if (movies > 0) _segment(context, movies, total, !showsOpen),
                  if (movies > 0 && shows > 0) const SizedBox(width: 3),
                  if (shows > 0) _segment(context, shows, total, showsOpen),
                ],
              ),
      ),
    );
  }

  Widget _segment(BuildContext context, int bytes, int total, bool open) =>
      Expanded(
        // En millièmes : un poids en octets déborde d'un flex sur le web.
        flex: (bytes * 1000 ~/ total).clamp(1, 1000),
        child: AnimatedContainer(
          duration: AppMotion.fade(context),
          curve: AppMotion.curve,
          color: open ? AppColors.textPrimary : AppColors.border,
        ),
      );
}

/// Un type et ce qu'il pèse ; la toucher l'ouvre.
class StorageKindTab extends StatelessWidget {
  const StorageKindTab({
    super.key,
    required this.icon,
    required this.name,
    required this.bytes,
    required this.total,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String name;
  final int bytes;
  final int total;

  /// « 412 films ».
  final String count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final share = total <= 0 ? 0 : (bytes * 100 / total).round();
    final size = formatBytes(bytes);
    final percent = tr('{0} %', [share]);
    return StorageTarget(
      label: name,
      value: [size, count, percent].join(', '),
      selected: selected,
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      builder: (context, state) => AnimatedContainer(
        duration: AppMotion.fade(context, AppMotion.micro),
        curve: AppMotion.curve,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: selected || state.hovered
              ? AppColors.surfaceElevated
              : AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? Colors.white.withValues(alpha: 0.28)
                : Colors.transparent,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                size,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.title3,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '$count · $percent',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.footnote,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
