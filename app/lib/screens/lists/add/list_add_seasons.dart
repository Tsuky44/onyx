import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/watch_list.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';

/// Où en est une ligne de « Ajouter » : à ajouter, ajoutée ici (la coche la
/// retire), ou déjà dans la liste avant l'ouverture.
enum ListAddState { addable, added, alreadyThere }

/// Les saisons d'une série, dépliées sous sa ligne dans « Ajouter » : chacune
/// se range seule, là où l'on veut dans la liste (ADR
/// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).
///
/// Le panneau garde ce qui est ajouté et en cours : ici, on charge les
/// saisons et on les montre.
class ListAddSeasons extends StatefulWidget {
  const ListAddSeasons({
    super.key,
    required this.mediaId,
    required this.tmdbId,
    required this.stateOf,
    required this.pendingOf,
    required this.onAdd,
    required this.onTakeBack,
  });

  /// La série : sa fiche du serveur, sinon son identifiant TMDB.
  final int mediaId;
  final int tmdbId;

  final ListAddState Function(int season) stateOf;
  final bool Function(int season) pendingOf;
  final void Function(int season) onAdd;
  final void Function(int season) onTakeBack;

  @override
  State<ListAddSeasons> createState() => _ListAddSeasonsState();
}

class _ListAddSeasonsState extends State<ListAddSeasons> {
  List<WatchListSeason>? _seasons;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final seasons = await context
          .read<ApiClient>()
          .getWatchListSeasons(mediaId: widget.mediaId, tmdbId: widget.tmdbId);
      if (mounted) setState(() => _seasons = seasons);
    } catch (error) {
      debugPrint('ListAddSeasons: seasons unavailable: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final seasons = _seasons;
    if (_failed) {
      return _Note(
        text: tr('Impossible de charger les saisons.'),
        action: tr('Réessayer'),
        onAction: _load,
      );
    }
    if (seasons == null) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(64, 10, 18, 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (seasons.isEmpty) {
      return _Note(text: tr('Aucune saison connue pour cette série.'));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final season in seasons)
          _SeasonRow(
            season: season,
            state: widget.stateOf(season.number),
            pending: widget.pendingOf(season.number),
            onAdd: () => widget.onAdd(season.number),
            onTakeBack: () => widget.onTakeBack(season.number),
          ),
      ],
    );
  }
}

class _SeasonRow extends StatelessWidget {
  const _SeasonRow({
    required this.season,
    required this.state,
    required this.pending,
    required this.onAdd,
    required this.onTakeBack,
  });

  final WatchListSeason season;
  final ListAddState state;
  final bool pending;
  final VoidCallback onAdd;
  final VoidCallback onTakeBack;

  @override
  Widget build(BuildContext context) {
    final label = watchListSeasonLabel(season.number)!;
    // TMDB nomme parfois une saison (« Livre 2 ») : ce nom s'ajoute au numéro,
    // qui reste ce qu'on range.
    final name = season.name.isEmpty || season.name == label
        ? label
        : '$label · ${season.name}';
    final facts = switch (state) {
      ListAddState.alreadyThere => tr('Déjà dans la liste'),
      _ => [
          if (season.year != null) season.year!,
          if (season.episodeCount > 0)
            trPlural(season.episodeCount, '{0} épisode', '{0} épisodes'),
          if (!season.onServer) tr('Pas sur le serveur'),
        ].join(' · '),
    };
    final onTap = pending
        ? null
        : switch (state) {
            ListAddState.addable => onAdd,
            ListAddState.added => onTakeBack,
            ListAddState.alreadyThere => null,
          };
    return InkWell(
      onTap: onTap,
      child: Padding(
        // En retrait sous l'affiche de la série : la saison lui appartient.
        padding: const EdgeInsets.fromLTRB(64, 4, 12, 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.subhead,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (facts.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      facts,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.footnote,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: onTap,
              tooltip: switch (state) {
                ListAddState.addable => tr('Ajouter {0} à la liste', [label]),
                ListAddState.added => tr('Retirer {0} de la liste', [label]),
                ListAddState.alreadyThere => tr('Déjà dans la liste'),
              },
              iconSize: 18,
              icon: pending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      state == ListAddState.addable
                          ? AppIcons.add
                          : AppIcons.check,
                      color: switch (state) {
                        ListAddState.addable => AppColors.textPrimary,
                        ListAddState.added => AppColors.success,
                        ListAddState.alreadyThere => AppColors.textMuted,
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Une ligne de texte à la place des saisons : rien à montrer, ou un échec
/// qu'on peut retenter.
class _Note extends StatelessWidget {
  const _Note({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(64, 6, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: AppType.footnote,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}
