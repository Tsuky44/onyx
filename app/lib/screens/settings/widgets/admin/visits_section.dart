import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/locale_formats.dart';
import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../services/api_client.dart';
import '../../../../services/live_activity_watch.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';
import '../settings_ui.dart';
import 'live_list.dart';
import 'online_now_section.dart';

/// « Connexions » : qui a ouvert Onyx, quand, où, et combien de temps.
///
/// Le journal se relit quand quelqu'un arrive ou part ([LiveActivityWatch]),
/// jamais en boucle.
class VisitsSection extends StatefulWidget {
  const VisitsSection(this.watch, {super.key, this.onOpenDevices});

  final LiveActivityWatch watch;
  final VoidCallback? onOpenDevices;

  @override
  State<VisitsSection> createState() => _VisitsSectionState();
}

class _VisitsSectionState extends State<VisitsSection> {
  static const _first = 6;
  static const _more = 20;

  /// Le plus que le serveur donne d'un coup.
  static const _most = 200;

  int _limit = _first;
  List<AppVisit>? _visits;
  bool _failed = false;
  String? _onlineKey;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    widget.watch.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    widget.watch.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final online = widget.watch.online;
    if (online == null) return;
    final key = [for (final app in online) app.sessionId].join(' ');
    if (key == _onlineKey) return;
    _onlineKey = key;
    _load();
  }

  Future<void> _load() async {
    final turn = ++_turn;
    try {
      final visits =
          await context.read<ApiClient>().getAppVisits(limit: _limit);
      if (!mounted || turn != _turn) return;
      setState(() {
        _visits = visits;
        _failed = false;
      });
    } catch (_) {
      // Le journal déjà lu reste à l'écran ; l'erreur est au journal
      // (ApiClient). Le prochain mouvement relit.
      if (!mounted || turn != _turn) return;
      setState(() => _failed = true);
    }
  }

  void _showMore() {
    _limit = (_limit + _more).clamp(0, _most);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final visits = _visits;
    return SettingsGroup(
      title: tr('Connexions'),
      trailing: widget.onOpenDevices == null
          ? null
          : TextButton(
              onPressed: widget.onOpenDevices,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: Text(tr('Appareils')),
            ),
      children: [
        if (visits == null)
          _failed
              ? SettingsEmptyNote(tr('Impossible de lire les connexions.'),
                  icon: Icons.cloud_off_rounded)
              : const SettingsLoading()
        else if (visits.isEmpty)
          SettingsEmptyNote(tr('Les prochaines connexions s’afficheront ici.'))
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LiveList<_Line>(
                  items: _lines(visits),
                  keyOf: (line) => line.visit.id,
                  // « Afficher plus » ajoute des lignes anciennes.
                  isNew: (line) => line.visit.online,
                  builder: (_, line) => _VisitRow(line),
                ),
                if (visits.length >= _limit && _limit < _most)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _showMore,
                      child: Text(tr('Afficher plus')),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  List<_Line> _lines(List<AppVisit> visits) {
    final now = DateTime.now();
    DateTime day(DateTime t) => DateTime(t.year, t.month, t.day);
    var shown = day(now);
    return [
      for (final (i, visit) in visits.indexed)
        () {
          final own = day(visit.startedAt);
          final heading = own == shown ? null : own;
          shown = own;
          return _Line(
            visit,
            heading: heading,
            yesterday: own == DateTime(now.year, now.month, now.day - 1),
            first: i == 0 || heading != null,
            last: i == visits.length - 1 || day(visits[i + 1].startedAt) != own,
          );
        }(),
    ];
  }
}

/// Une connexion et sa place dans la frise.
class _Line {
  const _Line(
    this.visit, {
    required this.heading,
    required this.yesterday,
    required this.first,
    required this.last,
  });

  final AppVisit visit;

  /// Le jour à annoncer au-dessus, quand il change. Aujourd'hui ne s'annonce
  /// pas.
  final DateTime? heading;
  final bool yesterday;

  /// Le trait ne dépasse ni la première ni la dernière connexion du jour.
  final bool first;
  final bool last;
}

class _VisitRow extends StatelessWidget {
  const _VisitRow(this.line);

  final _Line line;

  static const double _timeWidth = 46;
  static const double _dot = 10;
  static const double _dotTop = 14;

  @override
  Widget build(BuildContext context) {
    final visit = line.visit;
    final heading = line.heading;
    final row = Padding(
      // Le voile d'une arrivée déborde du texte au lieu de le toucher.
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Stack(
        children: [
          for (final (drawn, top, bottom) in [
            (!line.first, 0.0, null),
            (!line.last, _dotTop + _dot, 0.0),
          ])
            if (drawn)
              Positioned(
                left: _timeWidth + _dot / 2 - 1,
                top: top,
                bottom: bottom,
                height: bottom == null ? _dotTop : null,
                width: 2,
                child: const ColoredBox(color: AppColors.border),
              ),
          Positioned(
            left: _timeWidth,
            top: _dotTop,
            child: Container(
              width: _dot,
              height: _dot,
              decoration: BoxDecoration(
                color: visit.online ? AppColors.success : AppColors.textMuted,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: _timeWidth + _dot + 12,
                  child: Text(
                    LocaleFormats.time(visit.startedAt),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppType.subhead,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              visit.username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: AppType.body,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (visit.newSession) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                tr('Nouvel appareil'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.accentMuted,
                                  fontSize: AppType.footnote,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      DeviceLine(
                        label: visit.deviceLabel,
                        client: visit.client,
                        isLocal: visit.isLocal,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  visit.online
                      ? tr('En ligne')
                      : visit.length.inMinutes < 1
                          ? tr('moins d’1 min')
                          : formatWatchTime(visit.length.inSeconds),
                  style: TextStyle(
                    color: visit.online
                        ? AppColors.success
                        : AppColors.textSecondary,
                    fontSize: AppType.subhead,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (heading == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 2),
          child: Text(
            line.yesterday ? tr('Hier') : formatDay(heading, capitalize: true),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.footnote,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        row,
      ],
    );
  }
}
