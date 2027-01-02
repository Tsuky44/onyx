import 'package:material_ui/material_ui.dart';

import '../../../../l10n/locale_formats.dart';
import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_type.dart';
import '../settings_ui.dart';
import 'history_art.dart';
import 'history_days.dart';
import 'history_labels.dart';

/// La liste de l'Historique sur un écran de bureau : un jour par groupe, dont
/// l'en-tête reste en haut tant qu'on le parcourt, et une ligne par lecture.
/// Les épisodes d'affilée tiennent sur une ligne qui se déplie.
class HistoryFeed extends StatelessWidget {
  const HistoryFeed({
    super.key,
    required this.controller,
    required this.days,
    required this.showUsers,
    required this.selectedId,
    required this.openRuns,
    required this.fullRuns,
    required this.onSelect,
    required this.onOpenTitle,
    required this.onToggleRun,
    required this.onShowWholeRun,
    this.footer,
  });

  final ScrollController controller;
  final List<HistoryDay> days;

  /// Plusieurs comptes sont mêlés : l'en-tête d'un jour dit combien.
  final bool showUsers;
  final int? selectedId;

  /// Les suites dépliées, et celles dont on voit tous les épisodes, par
  /// [HistoryRun.id].
  final Set<int> openRuns;
  final Set<int> fullRuns;
  final ValueChanged<PlaybackHistoryEntry> onSelect;
  final ValueChanged<PlaybackHistoryEntry> onOpenTitle;
  final ValueChanged<HistoryRun> onToggleRun;
  final ValueChanged<HistoryRun> onShowWholeRun;
  final Widget? footer;

  /// Les épisodes d'une suite montrés avant « Afficher les autres ».
  static const int runPreview = 8;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = HistoryColumns.fitting(constraints.maxWidth);
      return CustomScrollView(
        controller: controller,
        slivers: [
          for (final day in days)
            SliverMainAxisGroup(
              key: ValueKey(day.day),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _DayHeader(day, showUsers: showUsers),
                ),
                _rows(day, columns),
              ],
            ),
          if (footer != null) SliverToBoxAdapter(child: footer),
        ],
      );
    });
  }

  Widget _rows(HistoryDay day, HistoryColumns columns) {
    Widget play(PlaybackHistoryEntry entry, {bool inRun = false}) =>
        HistoryPlayRow(
          key: ValueKey(entry.id),
          entry: entry,
          columns: columns,
          inRun: inRun,
          selected: entry.id == selectedId,
          onTap: () => onSelect(entry),
          onOpenTitle: entry.titleId > 0 ? () => onOpenTitle(entry) : null,
        );
    final rows = <Widget Function()>[
      for (final item in day.items)
        ...switch (item) {
          HistoryPlay(:final entry) => [() => play(entry)],
          HistoryRun() => [
              () => _RunRow(
                    key: ValueKey('run-${item.id}'),
                    run: item,
                    columns: columns,
                    open: openRuns.contains(item.id),
                    onTap: () => onToggleRun(item),
                  ),
              if (openRuns.contains(item.id)) ...[
                for (final entry in _shown(item))
                  () => play(entry, inRun: true),
                if (_shown(item).length < item.entries.length)
                  () => _ShowWholeRun(
                        count: item.entries.length - _shown(item).length,
                        onTap: () => onShowWholeRun(item),
                      ),
              ],
            ],
        },
    ];
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i](),
    );
  }

  Iterable<PlaybackHistoryEntry> _shown(HistoryRun run) =>
      fullRuns.contains(run.id) ? run.entries : run.entries.take(runPreview);
}

/// Les colonnes que la largeur de la liste permet. Une colonne retirée ne
/// perd rien : la fiche d'à côté dit tout.
class HistoryColumns {
  const HistoryColumns({required this.device, required this.quality});

  factory HistoryColumns.fitting(double width) =>
      HistoryColumns(device: width >= 900, quality: width >= 700);

  final bool device;
  final bool quality;

  static const double gap = 14;
  static const double art = 96;
  static const double who = 128;
  static const double deviceWidth = 142;
  static const double qualityWidth = 148;
  static const double time = 112;
}

const _hairline = BorderSide(color: Color(0x14FFFFFF));

const _primary = TextStyle(
  color: AppColors.textPrimary,
  fontSize: AppType.subhead,
  fontWeight: FontWeight.w600,
);

const _secondary = TextStyle(
  color: AppColors.textSecondary,
  fontSize: AppType.footnote,
  fontFeatures: [FontFeature.tabularFigures()],
);

Widget _line(String text, TextStyle style) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );

class _DayHeader extends SliverPersistentHeaderDelegate {
  const _DayHeader(this.day, {required this.showUsers});

  final HistoryDay day;
  final bool showUsers;

  static const double _height = 41;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      height: _height,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      // Opaque : les lignes passent dessous.
      decoration: const BoxDecoration(
        color: AppColors.surfaceElevated,
        border: Border(bottom: _hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: _line(
                historyDayLabel(day.day),
                const TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (day.complete)
            _line(
              [
                trPlural(day.entries.length, '{0} lecture', '{0} lectures'),
                if (showUsers && day.users > 1)
                  trPlural(day.users, '{0} compte', '{0} comptes'),
                formatWatchTime(day.watchedSeconds),
              ].join(' · '),
              _secondary,
            ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_DayHeader oldDelegate) =>
      day != oldDelegate.day || showUsers != oldDelegate.showUsers;
}

/// Une ligne de la liste : l'image, le titre, puis les colonnes.
class _RowFrame extends StatelessWidget {
  const _RowFrame({
    required this.onTap,
    required this.art,
    required this.title,
    required this.subtitle,
    required this.columns,
    required this.username,
    required this.trailing,
    this.hours,
    this.device = '',
    this.client = '',
    this.quality,
    this.selected = false,
    this.expanded,
    this.indent = 0,
  });

  final VoidCallback onTap;
  final Widget art;
  final String title;
  final Widget subtitle;
  final HistoryColumns columns;
  final String username;
  final Widget trailing;
  final String? hours;
  final String device;
  final String client;
  final Widget? quality;
  final bool selected;

  /// Null pour une ligne qui ne se déplie pas.
  final bool? expanded;
  final double indent;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      expanded: expanded,
      child: Material(
        color: selected
            ? Colors.white.withValues(alpha: 0.1)
            : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 78),
            padding: EdgeInsets.fromLTRB(11 + indent, 11, 16, 11),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: selected ? AppColors.textPrimary : Colors.transparent,
                  width: 3,
                ),
                bottom: _hairline,
              ),
            ),
            child: Row(
              children: [
                SizedBox(width: HistoryColumns.art, height: 54, child: art),
                const SizedBox(width: HistoryColumns.gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _line(
                        title,
                        const TextStyle(
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      subtitle,
                    ],
                  ),
                ),
                const SizedBox(width: HistoryColumns.gap),
                SizedBox(width: HistoryColumns.who, child: _who()),
                if (columns.device) ...[
                  const SizedBox(width: HistoryColumns.gap),
                  SizedBox(
                    width: HistoryColumns.deviceWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _line(device, _primary),
                        if (client.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          _line(client, _secondary),
                        ],
                      ],
                    ),
                  ),
                ],
                if (columns.quality) ...[
                  const SizedBox(width: HistoryColumns.gap),
                  SizedBox(width: HistoryColumns.qualityWidth, child: quality),
                ],
                const SizedBox(width: HistoryColumns.gap),
                SizedBox(width: HistoryColumns.time, child: trailing),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _who() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            UserAvatar(username, size: 20),
            const SizedBox(width: 7),
            Flexible(child: _line(username, _primary)),
          ],
        ),
        if (hours != null) ...[
          const SizedBox(height: 4),
          _line(hours!, _secondary),
        ],
      ],
    );
  }
}

class HistoryPlayRow extends StatelessWidget {
  const HistoryPlayRow({
    super.key,
    required this.entry,
    required this.columns,
    required this.selected,
    required this.onTap,
    required this.onOpenTitle,
    this.inRun = false,
  });

  final PlaybackHistoryEntry entry;
  final HistoryColumns columns;
  final bool selected;
  final VoidCallback onTap;

  /// Un clic sur la vignette ouvre le titre. Null quand il n'est plus dans la
  /// bibliothèque.
  final VoidCallback? onOpenTitle;

  /// Dépliée sous sa série : elle porte le nom de l'épisode.
  final bool inRun;

  @override
  Widget build(BuildContext context) {
    final quality = playQuality(entry);
    final outcome = playOutcomeLabel(entry);
    final detail = !entry.isEpisode
        ? tr('Film')
        : inRun
            ? entry.subtitle
            : entry.detail;
    return _RowFrame(
      onTap: onTap,
      selected: selected,
      indent: inRun ? 30 : 0,
      columns: columns,
      art: _art(),
      title: inRun ? entry.title : entry.headline,
      subtitle: Row(
        children: [
          // La colonne n'a pas la place : ce qui ne va pas se voit quand même.
          if (!columns.quality && quality != null && entry.hasIssue) ...[
            Tooltip(
              message: quality.label,
              child: PlayQualityDot(quality.color),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
              child:
                  _line(detail, _secondary.copyWith(fontSize: AppType.subhead))),
        ],
      ),
      username: entry.username,
      hours: playHours(entry),
      device: entry.deviceName,
      client: entry.client,
      quality: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SettingsPill(entry.playMethod.label,
              color: playMethodColor(entry.playMethod)),
          if (quality != null) ...[
            const SizedBox(height: 7),
            PlayQualityLabel(quality),
          ],
        ],
      ),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          _line(formatWatchTime(entry.watchedSeconds), _primary),
          if (entry.progress != null) ...[
            const SizedBox(height: 7),
            PlayProgressBar(entry),
          ],
          if (outcome != null) ...[
            const SizedBox(height: 6),
            _line(outcome, _secondary),
          ],
        ],
      ),
    );
  }

  Widget _art() {
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: HistoryArt(entry),
    );
    if (onOpenTitle == null) return image;
    return Tooltip(
      message: entry.isEpisode ? tr('Ouvrir la série') : tr('Ouvrir le film'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          image,
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              // Au clavier, le bouton de la fiche suffit : une ligne ne prend
              // qu'un cran de tabulation.
              canRequestFocus: false,
              onTap: onOpenTitle,
            ),
          ),
        ],
      ),
    );
  }
}

class _RunRow extends StatelessWidget {
  const _RunRow({
    super.key,
    required this.run,
    required this.columns,
    required this.open,
    required this.onTap,
  });

  final HistoryRun run;
  final HistoryColumns columns;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final newest = run.entries.first;
    final hours = tr('{0} à {1}', [
      LocaleFormats.time(run.entries.last.startedAt),
      LocaleFormats.time(newest.endedAt),
    ]);
    final issues = run.issues;
    return _RowFrame(
      onTap: onTap,
      expanded: open,
      columns: columns,
      art: _pile(),
      title: newest.headline,
      subtitle: _line('${run.label} · $hours',
          _secondary.copyWith(fontSize: AppType.subhead)),
      username: newest.username,
      device: newest.deviceName,
      // Repliée, la suite ne doit pas cacher ce qui s'est mal passé dedans.
      quality: issues == 0
          ? null
          : PlayQualityLabel((
              label: tr('{0} à problème', [issues]),
              color: AppColors.warning,
            )),
      trailing: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(child: _line(formatWatchTime(run.watchedSeconds), _primary)),
          const SizedBox(width: 10),
          Icon(
            open ? AppIcons.collapse : AppIcons.expand,
            size: 14,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }

  /// Les trois derniers épisodes, l'un sur l'autre.
  Widget _pile() {
    return Stack(
      children: [
        for (var i = 2; i >= 0; i--)
          Positioned(
            left: i * 7,
            top: i * 4,
            width: 82,
            height: 46,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: AppColors.surface, width: 1.5),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: HistoryArt(run.entries[i]),
              ),
            ),
          ),
      ],
    );
  }
}

class _ShowWholeRun extends StatelessWidget {
  const _ShowWholeRun({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(left: 36),
      decoration: const BoxDecoration(border: Border(bottom: _hairline)),
      child: TextButton(
        onPressed: onTap,
        child: Text(trPlural(count, 'Afficher l’autre épisode',
            'Afficher les {0} autres épisodes')),
      ),
    );
  }
}
