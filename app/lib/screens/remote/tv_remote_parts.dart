import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/remote_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../widgets/global/app_network_image.dart';

/// Les morceaux de la télécommande plein écran (`tv_remote_screen.dart`) :
/// l'image du titre, la rangée des commandes, les onglets et « À suivre ».

/// L'image du titre en 16:9, comme l'en-tête d'une fiche, avec « Passer
/// l'intro » posé dessus comme sur l'image de la télé. Sans fond large, c'est
/// l'affiche, recadrée.
class TvRemoteArtwork extends StatelessWidget {
  const TvRemoteArtwork({
    super.key,
    required this.url,
    required this.deviceName,
    this.skipLabel,
    this.onSkip,
  });

  final String? url;
  final String deviceName;

  /// « Passer l'intro » ou « Passer le récap » ; nul sans bouton.
  final String? skipLabel;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          boxShadow: [
            BoxShadow(
                color: Color(0x8C000000),
                blurRadius: 40,
                offset: Offset(0, 18)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AppNetworkImage(
                  url: url,
                  errorWidget: const ColoredBox(
                    color: AppColors.surfaceElevated,
                    child: Icon(AppIcons.movie,
                        size: 44, color: AppColors.textMuted),
                  ),
                ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: _Badge(text: tr('Sur {0}', [deviceName])),
                ),
                if (skipLabel != null)
                  Positioned(
                    right: 12,
                    bottom: 10,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.textPrimary,
                        foregroundColor: AppColors.background,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        textStyle: const TextStyle(
                            fontSize: AppType.subhead,
                            fontWeight: FontWeight.w600),
                      ),
                      onPressed: onSkip,
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(AppIcons.forward, size: 16),
                      label: Text(skipLabel!),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.posterTag,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(AppIcons.television,
                  size: 13, color: AppColors.accent),
              const SizedBox(width: 6),
              Text(text,
                  style: const TextStyle(
                      fontSize: AppType.caption, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
}

/// Épisode précédent, −10 s, lecture/pause, +10 s, épisode suivant.
class TvRemoteTransport extends StatelessWidget {
  const TvRemoteTransport({
    super.key,
    required this.paused,
    required this.onToggle,
    required this.onBack,
    required this.onForward,
    this.onPrevious,
    this.onNext,
  });

  final bool paused;

  /// Nul tant que le titre démarre.
  final VoidCallback? onToggle;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            iconSize: 30,
            tooltip: tr('Épisode précédent'),
            icon: const Icon(Icons.skip_previous_rounded),
            onPressed: onPrevious,
          ),
          IconButton(
            iconSize: 34,
            tooltip: tr('Reculer de 10 secondes'),
            icon: const Icon(Icons.replay_10_rounded),
            onPressed: onBack,
          ),
          SizedBox.square(
            dimension: 72,
            child: IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: AppColors.textPrimary,
                foregroundColor: AppColors.background,
              ),
              iconSize: 34,
              tooltip: paused ? tr('Lecture') : tr('Pause'),
              icon: Icon(paused ? AppIcons.play : AppIcons.pause),
              onPressed: onToggle,
            ),
          ),
          IconButton(
            iconSize: 34,
            tooltip: tr('Avancer de 10 secondes'),
            icon: const Icon(Icons.forward_10_rounded),
            onPressed: onForward,
          ),
          IconButton(
            iconSize: 30,
            tooltip: tr('Épisode suivant'),
            icon: const Icon(Icons.skip_next_rounded),
            onPressed: onNext,
          ),
        ],
      );
}

/// Les onglets du bas, en contrôle segmenté.
class TvRemoteTabs extends StatelessWidget {
  const TvRemoteTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == selected,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        backgroundColor: i == selected
                            ? AppColors.surfaceHover
                            : Colors.transparent,
                        foregroundColor: i == selected
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9)),
                        textStyle: TextStyle(
                            fontSize: AppType.subhead,
                            fontWeight: i == selected
                                ? FontWeight.w600
                                : FontWeight.w500),
                      ),
                      onPressed: () => onSelect(i),
                      child: Text(labels[i]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
}

/// « À suivre » : les épisodes voisins que la télé annonce, et la fiche de la
/// série pour tous les autres.
class TvRemoteUpNext extends StatelessWidget {
  const TvRemoteUpNext({
    super.key,
    required this.state,
    required this.onNext,
    required this.onPrevious,
    required this.onDetails,
  });

  final RemotePlayerState state;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  /// Nul pendant l'ouverture de la fiche.
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final next = state.nextEpisode;
    final previous = state.previousEpisode;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Material(
        color: AppColors.surface,
        child: Column(
          children: [
            if (next != null)
              _EpisodeTile(
                caption: tr('Épisode suivant'),
                title: next.title,
                icon: Icons.skip_next_rounded,
                onTap: onNext,
              ),
            if (previous != null) ...[
              if (next != null)
                const Divider(height: 1, indent: 16, color: AppColors.border),
              _EpisodeTile(
                caption: tr('Épisode précédent'),
                title: previous.title,
                icon: Icons.skip_previous_rounded,
                onTap: onPrevious,
              ),
            ],
            if (next != null || previous != null)
              const Divider(height: 1, indent: 16, color: AppColors.border),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading:
                  const Icon(AppIcons.series, color: AppColors.textSecondary),
              title: Text(tr('Tous les épisodes')),
              trailing: const Icon(AppIcons.chevronRight,
                  size: 18, color: AppColors.textMuted),
              onTap: onDetails,
            ),
          ],
        ),
      ),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({
    required this.caption,
    required this.title,
    required this.icon,
    required this.onTap,
  });

  final String caption;
  final String title;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        leading: Icon(icon, color: AppColors.textSecondary),
        title: Text(caption,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppType.footnote)),
        subtitle: Text(
          title.isEmpty ? '—' : title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.callout,
              fontWeight: FontWeight.w600),
        ),
        trailing: const Icon(AppIcons.play, size: 20),
        onTap: onTap,
      );
}
