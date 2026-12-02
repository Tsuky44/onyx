import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';
import '../settings_ui.dart';

/// L'historique en tableau, sur un écran de bureau : une ligne par lecture,
/// des colonnes qu'on parcourt du regard (heure, compte, titre, appareil,
/// méthode, temps regardé), un intertitre par jour. La ligne choisie reste
/// éclairée ; son journal s'ouvre à côté.
class HistoryTable extends StatelessWidget {
  const HistoryTable({
    super.key,
    required this.days,
    required this.selectedId,
    required this.onSelect,
    this.showUser = true,
    this.footer,
  });

  /// Les lectures par jour, du plus récent au plus ancien, avec le libellé
  /// du jour (« Aujourd'hui », « Hier », « Lundi 30 novembre »).
  final List<(String, List<PlaybackHistoryEntry>)> days;
  final int? selectedId;
  final ValueChanged<PlaybackHistoryEntry> onSelect;
  final bool showUser;

  /// « Charger plus », sous la dernière ligne.
  final Widget? footer;

  /// La largeur sous laquelle le tableau n'a plus la place de ses colonnes :
  /// la page reprend alors les lignes de l'historique.
  static const double minWidth = 760;

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _Columns(
            showUser: showUser,
            cells: [
              tr('Heure'),
              if (showUser) tr('Compte'),
              tr('Titre'),
              tr('Appareil'),
              tr('Méthode'),
              tr('Regardé'),
            ].map(_heading).toList(),
          ),
          for (final (label, entries) in days) ...[
            _DayHeading(label, entries),
            for (final entry in entries)
              _Row(
                entry: entry,
                showUser: showUser,
                selected: entry.id == selectedId,
                onTap: () => onSelect(entry),
              ),
          ],
          if (footer != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: footer),
        ],
      ),
    );
  }

  static Widget _heading(String label) => Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: AppType.footnote,
          fontWeight: FontWeight.w600,
        ),
      );
}

/// Les colonnes, partagées par l'en-tête et chaque ligne pour qu'elles
/// s'alignent.
class _Columns extends StatelessWidget {
  const _Columns({required this.showUser, required this.cells});

  final bool showUser;
  final List<Widget> cells;

  @override
  Widget build(BuildContext context) {
    final widths = <int?>[
      56,
      if (showUser) 120,
      null,
      150,
      124,
      104,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            if (widths[i] == null)
              Expanded(child: cells[i])
            else
              SizedBox(
                width: widths[i]!.toDouble(),
                child: i == cells.length - 1
                    ? Align(alignment: Alignment.centerRight, child: cells[i])
                    : cells[i],
              ),
          ],
        ],
      ),
    );
  }
}

class _DayHeading extends StatelessWidget {
  const _DayHeading(this.label, this.entries);

  final String label;
  final List<PlaybackHistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final total = entries.fold<int>(0, (sum, e) => sum + e.watchedSeconds);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.025),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            formatWatchTime(total),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.footnote,
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.entry,
    required this.showUser,
    required this.selected,
    required this.onTap,
  });

  final PlaybackHistoryEntry entry;
  final bool showUser;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final clock = '${entry.startedAt.hour.toString().padLeft(2, '0')}:'
        '${entry.startedAt.minute.toString().padLeft(2, '0')}';
    final progress = entry.durationSeconds <= 0
        ? null
        : (entry.positionSeconds / entry.durationSeconds).clamp(0.0, 1.0);
    const secondary = TextStyle(
      color: AppColors.textSecondary,
      fontSize: AppType.subhead,
    );
    final title = entry.detail.isEmpty
        ? entry.headline
        : '${entry.headline} · ${entry.subtitle}';
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
              ),
            ),
            child: _Columns(
              showUser: showUser,
              cells: [
                Text(
                  clock,
                  style: secondary.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (showUser)
                  Row(
                    children: [
                      UserAvatar(entry.username, size: 20),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          entry.username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: AppType.subhead),
                        ),
                      ),
                    ],
                  ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  entry.deviceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: secondary,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SettingsPill(entry.playMethod.label,
                      color: playMethodColor(entry.playMethod)),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (progress != null) ...[
                      SizedBox(
                        width: 36,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 4,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.1),
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      formatWatchTime(entry.watchedSeconds),
                      style: secondary.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
