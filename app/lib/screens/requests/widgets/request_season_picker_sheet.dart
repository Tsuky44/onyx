import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/media_request.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import 'request_season_panel.dart' show seasonTitle;
import 'request_status_badge.dart';

/// Les saisons d'une série, à cocher une à une : « Compléter » une demande,
/// ou « Demander » quand MediaHub laisse choisir les saisons
/// ([RequestAccess.seasonChoice]). Celles qu'on ne peut plus demander sont
/// là aussi, éteintes, avec leur état. Rend les numéros cochés, ou `null` si
/// on referme sans rien envoyer.
class RequestSeasonPickerSheet extends StatefulWidget {
  const RequestSeasonPickerSheet({
    super.key,
    required this.details,
    this.completing = true,
  });

  final RequestMediaDetails details;

  /// `true` : on ajoute des saisons à une demande ; `false` : première
  /// demande de la série.
  final bool completing;

  static Future<List<int>?> show(
    BuildContext context,
    RequestMediaDetails details, {
    bool completing = true,
  }) {
    return showDialog<List<int>>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (_) => RequestSeasonPickerSheet(
        details: details,
        completing: completing,
      ),
    );
  }

  @override
  State<RequestSeasonPickerSheet> createState() =>
      _RequestSeasonPickerSheetState();
}

class _RequestSeasonPickerSheetState extends State<RequestSeasonPickerSheet> {
  final _picked = <int>{};

  /// Les saisons qu'on peut cocher.
  List<RequestSeason> get _seasons => widget.details.requestableSeasons;

  /// Toutes les saisons de la série, hors épisodes spéciaux : celles qu'on
  /// ne peut plus demander restent à l'écran, avec leur état. Sans elles, la
  /// liste commençait à la saison 3 sans dire que les deux premières étaient
  /// déjà là.
  List<RequestSeason> get _all => [
        for (final season in widget.details.seasons)
          if (season.number > 0) season
      ];

  bool get _allPicked => _picked.length == _seasons.length;

  int get _pickedEpisodes => _seasons
      .where((season) => _picked.contains(season.number))
      .fold(0, (sum, season) => sum + season.episodeCount);

  void _toggle(int number) {
    setState(() => _picked.contains(number)
        ? _picked.remove(number)
        : _picked.add(number));
  }

  void _toggleAll() {
    setState(() {
      if (_allPicked) {
        _picked.clear();
      } else {
        _picked.addAll(_seasons.map((season) => season.number));
      }
    });
  }

  /// Ce que la bibliothèque a déjà d'une saison à moitié là, sinon son
  /// nombre d'épisodes.
  String _subtitle(RequestSeason season) {
    if (season.status == RequestMediaStatus.partial &&
        season.availableEpisodes > 0) {
      return tr('{0} épisodes sur {1} déjà là',
          [season.availableEpisodes, season.episodeCount]);
    }
    return season.episodeCount > 0
        ? tr('{0} épisodes', [season.episodeCount])
        : '';
  }

  @override
  Widget build(BuildContext context) {
    final compact = AppLayout.isCompact(context);
    final size = MediaQuery.sizeOf(context);
    final requestable = {for (final season in _seasons) season.number};
    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 32,
        vertical: compact ? 24 : 40,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppColors.glassBorder),
      ),
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxWidth: 620, maxHeight: size.height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(compact),
            if (compact && _seasons.length > 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _toggleAllButton(),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Deux colonnes dès qu'une tuile y garde sa place.
                    const gap = 8.0;
                    final columns = constraints.maxWidth >= 460 ? 2 : 1;
                    final width =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final season in _all)
                          SizedBox(
                            width: width,
                            child: SeasonPickTile(
                              title: seasonTitle(season),
                              subtitle: _subtitle(season),
                              status: season.status,
                              picked: _picked.contains(season.number),
                              onToggle: requestable.contains(season.number)
                                  ? () => _toggle(season.number)
                                  : null,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
            _footer(),
          ],
        ),
      ),
    );
  }

  Widget _toggleAllButton() => TextButton(
        onPressed: _toggleAll,
        child:
            Text(_allPicked ? tr('Tout décocher') : tr('Tout ce qui manque')),
      );

  Widget _header(bool compact) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.completing
                      ? tr('Compléter la demande')
                      : tr('Choisir les saisons'),
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.headline,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.completing
                      ? tr('Cochez les saisons à ajouter.')
                      : tr('Cochez les saisons à demander.'),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                  ),
                ),
              ],
            ),
          ),
          // Sur téléphone, le bouton passe sous le titre : à côté, il le
          // pliait sur trois lignes.
          if (_seasons.length > 1 && !compact) _toggleAllButton(),
          IconButton(
            tooltip: tr('Fermer'),
            icon: const Icon(AppIcons.close, color: AppColors.textSecondary),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  /// Ce qui va partir, en clair, à côté du bouton qui l'envoie.
  Widget _footer() {
    final count = _picked.length;
    final episodes = _pickedEpisodes;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.glassBorder)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              count == 0
                  ? tr('Aucune saison cochée')
                  : [
                      trPlural(count, '{0} saison', '{0} saisons'),
                      if (episodes > 0)
                        trPlural(episodes, '{0} épisode', '{0} épisodes'),
                    ].join('  ·  '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: count == 0
                    ? AppColors.textSecondary
                    : AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: AppType.subhead,
              ),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: count == 0
                ? null
                : () => Navigator.of(context).pop(_picked.toList()..sort()),
            icon: const Icon(AppIcons.add, size: 18),
            label: Text(count == 0
                ? tr('Demander')
                : trPlural(
                    count, 'Demander {0} saison', 'Demander {0} saisons')),
          ),
        ],
      ),
    );
  }
}

/// Une saison du choix : une case à cocher quand on peut la demander
/// ([onToggle]), sinon son état (« Disponible », « En attente »), éteinte.
class SeasonPickTile extends StatefulWidget {
  const SeasonPickTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.picked,
    required this.onToggle,
  });

  final String title;
  final String subtitle;
  final RequestMediaStatus status;
  final bool picked;

  /// Nul pour une saison déjà là ou déjà demandée.
  final VoidCallback? onToggle;

  @override
  State<SeasonPickTile> createState() => _SeasonPickTileState();
}

class _SeasonPickTileState extends State<SeasonPickTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onToggle != null;
    final picked = widget.picked;
    return Semantics(
      checked: enabled ? picked : null,
      enabled: enabled,
      child: Material(
        color: picked
            ? AppColors.accent.withValues(alpha: 0.10)
            : (enabled ? AppColors.surfaceElevated : Colors.transparent),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onToggle,
          onFocusChange: (focused) {
            if (_focused != focused) setState(() => _focused = focused);
          },
          child: AnimatedContainer(
            duration: AppMotion.fade(context, AppMotion.micro),
            curve: AppMotion.curve,
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _focused
                    ? AppColors.focus
                    : (picked ? AppColors.accent : AppColors.border),
                width: _focused ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                _CheckBox(picked: picked, enabled: enabled),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: enabled
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w700,
                          fontSize: AppType.body,
                        ),
                      ),
                      if (widget.subtitle.isNotEmpty)
                        Text(
                          widget.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppType.footnote,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!enabled) ...[
                  const SizedBox(width: 8),
                  RequestStatusBadge(status: widget.status),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckBox extends StatelessWidget {
  const _CheckBox({required this.picked, required this.enabled});

  final bool picked;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: picked
            ? AppColors.accent
            : (enabled ? Colors.transparent : AppColors.surfaceHover),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: picked
              ? AppColors.accent
              : (enabled ? AppColors.textMuted : AppColors.surfaceHover),
          width: 2,
        ),
      ),
      // Une saison déjà là ou déjà demandée : une case grise, déjà cochée,
      // qu'on ne prend pas pour une case à cocher.
      child: picked || !enabled
          ? Icon(AppIcons.check,
              size: 12,
              color: picked ? AppColors.onAccent : AppColors.textMuted)
          : null,
    );
  }
}
