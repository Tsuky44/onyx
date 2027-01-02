import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/locale_formats.dart';
import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_type.dart';
import '../../../../utils/format.dart';
import '../../playback_logs_screen.dart';
import '../settings_ui.dart';
import 'history_art.dart';
import 'history_days.dart';
import 'history_labels.dart';

/// Tout ce que le serveur sait d'une lecture, à côté de la liste : l'image et
/// le titre à ouvrir, le déroulé, ce que le titre pèse sur le serveur, les
/// mesures et le journal. Elle défile seule.
///
/// À donner avec une clé par lecture : chacune charge son journal.
class HistoryPlayCard extends StatefulWidget {
  const HistoryPlayCard({
    super.key,
    required this.entry,
    required this.titleStats,
    required this.logOpen,
    required this.onToggleLog,
    required this.onOpenTitle,
  });

  final PlaybackHistoryEntry entry;

  /// Le serveur compte les lectures d'un titre (`history_details`).
  final bool titleStats;

  /// Le journal est déplié. Tenu par la page, pour qu'il le reste d'une
  /// lecture à l'autre.
  final bool logOpen;
  final VoidCallback onToggleLog;
  final ValueChanged<PlaybackHistoryEntry> onOpenTitle;

  @override
  State<HistoryPlayCard> createState() => _HistoryPlayCardState();
}

class _HistoryPlayCardState extends State<HistoryPlayCard> {
  /// Null tant que le journal n'est pas arrivé.
  PlaybackLogs? _logs;
  String? _error;
  HistoryTitleStats? _title;

  @override
  void initState() {
    super.initState();
    _loadLogs();
    if (widget.titleStats) _loadTitle();
  }

  @override
  void didUpdateWidget(HistoryPlayCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // La même lecture a avancé depuis : son journal aussi.
    if (oldWidget.entry.endedAt != widget.entry.endedAt) _loadLogs();
  }

  Future<void> _loadLogs() async {
    try {
      final logs =
          await context.read<ApiClient>().getPlaybackLogs(widget.entry.id);
      if (!mounted) return;
      setState(() {
        _logs = logs;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error =
          settingsErrorText(e, tr('Impossible de charger ce journal.')));
    }
  }

  Future<void> _loadTitle() async {
    try {
      final title =
          await context.read<ApiClient>().getHistoryTitleStats(widget.entry.id);
      if (mounted) setState(() => _title = title);
    } catch (_) {
      // Trois chiffres de contexte : sans eux, la fiche garde tout le reste.
    }
  }

  Future<void> _copy(PlaybackLogs logs) async {
    await copyPlaybackLog(widget.entry, logs);
    if (mounted) showSettingsSnack(context, tr('Journal copié.'));
  }

  @override
  Widget build(BuildContext context) {
    final logs = _logs;
    final title = _title;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _hero()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            sliver: SliverList.list(children: [
              _who(),
              ..._section(
                title: tr('Déroulé'),
                trailing: _muted(historyDayLabel(DateTime(
                    widget.entry.startedAt.year,
                    widget.entry.startedAt.month,
                    widget.entry.startedAt.day))),
                child: _timeline(),
              ),
              if (title != null)
                ..._section(
                  title: tr('Sur le serveur'),
                  trailing: _muted(widget.entry.isEpisode
                      ? tr('Toute la série, tous les comptes')
                      : tr('Tous les comptes')),
                  child: _Facts(columns: 3, facts: [
                    (
                      tr('Vu par'),
                      trPlural(title.users, '{0} compte', '{0} comptes'),
                      null
                    ),
                    (
                      tr('Lancé'),
                      trPlural(title.plays, '{0} lecture', '{0} lectures'),
                      null
                    ),
                    (
                      tr('Temps total'),
                      formatWatchTime(title.watchedSeconds),
                      null
                    ),
                  ]),
                ),
              ..._section(
                title: tr('Qualité de lecture'),
                trailing: _quality(logs),
                child: _measures(logs),
              ),
              if (logs != null && logs.hasLines) _logHeader(logs),
            ]),
          ),
          if (logs != null && logs.hasLines && widget.logOpen)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              sliver: SliverList.builder(
                itemCount: logs.lines.length,
                itemBuilder: (_, i) => PlaybackLogRow(line: logs.lines[i]),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }

  Widget _hero() {
    final entry = widget.entry;
    final openable = entry.titleId > 0;
    final open = entry.isEpisode ? tr('Ouvrir la série') : tr('Ouvrir le film');
    return SizedBox(
      height: 212,
      child: Stack(
        fit: StackFit.expand,
        children: [
          HistoryArt(entry, large: true),
          // Le titre se lit sur n'importe quelle image, et le bas de celle-ci
          // se fond dans la carte.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00141414), Color(0xB3141414), AppColors.surface],
                stops: [0.3, 0.72, 1],
              ),
            ),
          ),
          if (openable)
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  // Le bouton dit la même chose au clavier et au lecteur
                  // d'écran : l'image n'est que la grande cible de la souris.
                  excludeFromSemantics: true,
                  canRequestFocus: false,
                  onTap: () => widget.onOpenTitle(entry),
                ),
              ),
            ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 8,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: IgnorePointer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          entry.headline,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppType.choiceTitle,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          entry.isEpisode ? entry.detail : tr('Film'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppType.callout,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (openable) ...[
                  const SizedBox(width: 12),
                  // Borné : avec un texte agrandi, le titre garde sa place.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: FilledButton(
                      onPressed: () => widget.onOpenTitle(entry),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              open,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(AppIcons.chevronRight, size: 14),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _who() {
    final entry = widget.entry;
    return Row(
      children: [
        UserAvatar(entry.username),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (entry.deviceName.isNotEmpty) entry.deviceName,
                  if (entry.client.isNotEmpty) entry.client,
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.subhead,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        SettingsPill(entry.playMethod.label,
            color: playMethodColor(entry.playMethod)),
      ],
    );
  }

  Widget _timeline() {
    final entry = widget.entry;
    final paused = entry.endedAt.difference(entry.startedAt).inSeconds -
        entry.watchedSeconds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayProgressBar(entry, height: 6),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _muted(playOutcomeLabel(entry) ?? '')),
            _muted(entry.durationSeconds <= 0
                ? formatWatchTime(entry.watchedSeconds)
                : tr('{0} sur {1}', [
                    formatWatchTime(entry.watchedSeconds),
                    formatWatchTime(entry.durationSeconds),
                  ])),
          ],
        ),
        const SizedBox(height: 14),
        _Facts(columns: 4, facts: [
          (tr('Début'), LocaleFormats.time(entry.startedAt), null),
          (
            tr('Fin'),
            entry.active ? tr('En cours') : LocaleFormats.time(entry.endedAt),
            null
          ),
          // Le lecteur se signale toutes les quinze secondes : un écart plus
          // court n'est pas une pause.
          (
            tr('Pauses'),
            paused < 15 ? tr('Aucune') : formatWatchTime(paused),
            null
          ),
          (tr('Position'), formatPlaybackTime(entry.positionSeconds), null),
        ]),
      ],
    );
  }

  Widget? _quality(PlaybackLogs? logs) {
    final quality = playQuality(widget.entry);
    if (quality != null) return PlayQualityLabel(quality);
    // Un serveur d'avant ne range pas l'état sur la ligne : le journal le dit.
    if (logs != null && logs.hasError) {
      return PlayQualityLabel((label: tr('Erreur'), color: AppColors.error));
    }
    return null;
  }

  Widget _measures(PlaybackLogs? logs) {
    if (_error != null) {
      return Row(
        children: [
          Expanded(child: _muted(_error!)),
          TextButton(onPressed: _loadLogs, child: Text(tr('Réessayer'))),
        ],
      );
    }
    if (logs == null) return const SettingsLoading();
    final stats = logs.stats;
    if (stats == null || stats.isEmpty) {
      return _muted(logs.hasLines
          ? tr('Cette lecture n’a pas envoyé de mesures.')
          : tr('Ni mesures ni journal : l’appareil n’en a pas envoyé, ou le '
              'serveur ne les a plus. Il ne garde que ceux des dernières '
              'lectures.'));
    }
    return _Facts(columns: 3, facts: [
      for (final metric in describePlaybackStats(stats))
        (
          metric.label,
          metric.value,
          metric.tone == MetricTone.plain ? null : metric.tone.color
        ),
    ]);
  }

  Widget _logHeader(PlaybackLogs logs) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: DecoratedBox(
        decoration: const BoxDecoration(border: Border(top: _hairline)),
        child: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  expanded: widget.logOpen,
                  child: InkWell(
                    onTap: widget.onToggleLog,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Icon(
                            widget.logOpen
                                ? AppIcons.expand
                                : AppIcons.chevronRight,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          _heading(tr('Journal du lecteur')),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: tr('Copier'),
                onPressed: () => _copy(logs),
                iconSize: 16,
                icon: const Icon(AppIcons.copy),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _hairline = BorderSide(color: Color(0x14FFFFFF));

  List<Widget> _section({
    required String title,
    required Widget? trailing,
    required Widget child,
  }) =>
      [
        const SizedBox(height: 16),
        const Divider(height: 1, thickness: 1, color: Color(0x14FFFFFF)),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _heading(title),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              Flexible(child: trailing),
            ],
          ],
        ),
        const SizedBox(height: 12),
        child,
      ];

  static Widget _heading(String text) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: AppType.body,
          fontWeight: FontWeight.w700,
        ),
      );

  static Widget _muted(String text) => Text(
        text,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: AppType.subhead,
          height: 1.35,
        ),
      );
}

/// Des valeurs sous leur intitulé, en colonnes alignées d'un bloc à l'autre de
/// la fiche.
class _Facts extends StatelessWidget {
  const _Facts({required this.columns, required this.facts});

  final int columns;

  /// Intitulé, valeur, et sa couleur quand elle dit quelque chose.
  final List<(String, String, Color?)> facts;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var row = 0; row < facts.length; row += columns)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = row; i < row + columns; i++) ...[
                  if (i > row) const SizedBox(width: 12),
                  Expanded(
                    // La troisième reçoit les noms de décodeur, les plus
                    // longs.
                    flex: columns == 3 && i == row + 2 ? 12 : 10,
                    child: i < facts.length
                        ? _fact(facts[i])
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _fact((String, String, Color?) fact) {
    final (label, value, color) = fact;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppType.footnote,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color ?? AppColors.textPrimary,
            fontSize: AppType.body,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
