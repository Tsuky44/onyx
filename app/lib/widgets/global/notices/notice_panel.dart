import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_notice.dart';
import '../../../services/notices/notices.dart';
import '../../../services/notices/server_bell_feed.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_region.dart';
import 'bell_line.dart';
import 'notice_panel_line.dart';
import 'notice_panel_row.dart';
import 'notice_style.dart';

/// Ce qu'on choisit dans la cloche, et qui la ferme.
sealed class NoticePanelChoice {
  const NoticePanelChoice();
}

final class NoticePanelOpen extends NoticePanelChoice {
  const NoticePanelOpen(this.line, {this.action = NoticeAction.open});
  final BellLine line;
  final String action;
}

final class NoticePanelSettings extends NoticePanelChoice {
  const NoticePanelSettings();
}

/// L'historique de la cloche, posé sous elle comme le menu du compte : ce que
/// le serveur garde pour le compte, et ce que l'app a dit sur cet appareil
/// (ADR 2026-12-25-fytroz-notifications-par-groupes).
///
/// Il reste vivant tant qu'il est ouvert : un téléchargement y avance, une
/// demande acceptée y change de texte.
class NoticePanel extends StatefulWidget {
  const NoticePanel({
    super.key,
    required this.center,
    required this.feed,
    required this.scale,
    required this.onChoice,
    this.onDecide,
  });

  final NoticeCenter center;
  final ServerBellFeed feed;
  final double scale;
  final ValueChanged<NoticePanelChoice> onChoice;

  /// Accepte ou refuse sans fermer la cloche ; rend vrai quand c'est fait.
  /// [reason] : le motif tapé dans la ligne, null pour le demander.
  final Future<bool> Function(ServerNotice notice, String action,
      {String? reason})? onDecide;

  static const double width = 460;

  @override
  State<NoticePanel> createState() => _NoticePanelState();
}

class _NoticePanelState extends State<NoticePanel> {
  BellFilter _filter = BellFilter.all;

  /// La ligne dépliée : une seule, pour que la cloche garde sa taille.
  String? _expanded;

  void _markRead(BellLine line) {
    if (line.read) return;
    final notice = line.notice;
    if (notice != null) {
      widget.feed.markRead([notice.id]);
    } else {
      widget.center.markRead(line.id);
    }
  }

  void _select(BellLine line) {
    _markRead(line);
    if (line.hasDetails) {
      setState(() => _expanded = _expanded == line.id ? null : line.id);
    } else if (line.opens) {
      widget.onChoice(NoticePanelOpen(line));
    }
  }

  void _markAllRead() {
    widget.feed.markRead();
    widget.center.markRead();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.scale;
    return Container(
      width: NoticePanel.width * s,
      padding: EdgeInsets.all(12 * s),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(20 * s),
        border: Border.all(color: AppColors.glassBorder),
        boxShadow: NoticeStyle.shadow(s),
      ),
      child: TvRegion.list(
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.center, widget.feed]),
          builder: (context, _) => _content(s),
        ),
      ),
    );
  }

  Widget _content(double s) {
    final lines = BellLine.merge(widget.feed.items, widget.center.history);
    final filters = BellFilter.forLines(lines);
    // Le filtre choisi peut perdre sa dernière ligne pendant qu'on regarde.
    final filter = filters.contains(_filter) ? _filter : BellFilter.all;
    final shown = lines.where(filter.keeps).toList();
    final now = DateTime.now();
    String? day;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(s, unread: lines.any((line) => !line.read)),
        if (filters.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(6 * s, 2 * s, 6 * s, 6 * s),
            child: Wrap(
              spacing: 6 * s,
              runSpacing: 6 * s,
              children: [
                for (final choice in filters)
                  NoticePanelButton(
                    label: choice.label,
                    scale: s,
                    primary: choice == filter,
                    round: true,
                    onPressed: () => setState(() => _filter = choice),
                  ),
              ],
            ),
          ),
        if (shown.isEmpty)
          NoticePanelRow(
            scale: s,
            first: true,
            label: tr('Rien de nouveau pour l’instant.'),
            // Une ligne qui prend le focus, pour que la télécommande ait
            // où se poser ; la toucher ferme la cloche.
            onSelect: () => Navigator.of(context).maybePop(),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 22 * s),
              child: Text(
                tr('Rien de nouveau pour l’instant.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.body * s,
                ),
              ),
            ),
          )
        else
          for (final (index, line) in shown.indexed) ...[
            if (bellDay(line.at, now) != day)
              Padding(
                padding: EdgeInsets.fromLTRB(10 * s, 10 * s, 10 * s, 4 * s),
                child: Text(
                  day = bellDay(line.at, now),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote * s,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            NoticePanelLine(
              key: ValueKey(line.id),
              line: line,
              first: index == 0,
              expanded: _expanded == line.id,
              scale: s,
              now: now,
              onSelect: () => _select(line),
              onOpen: (action) {
                _markRead(line);
                widget.onChoice(NoticePanelOpen(line, action: action));
              },
              onDecide: widget.onDecide,
            ),
          ],
      ],
    );
  }

  Widget _header(double s, {required bool unread}) {
    // Sur un téléphone, la phrase entière couperait « Notifications » en deux.
    final short = MediaQuery.sizeOf(context).width < NoticePanel.width * s;
    return Padding(
      padding: EdgeInsets.fromLTRB(10 * s, 4 * s, 2 * s, 8 * s),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr('Notifications'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: AppType.title3 * s,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (unread)
            NoticePanelRow(
              scale: s,
              compact: true,
              label: tr('Tout marquer comme lu'),
              onSelect: _markAllRead,
              child: Text(
                short ? tr('Tout lire') : tr('Tout marquer comme lu'),
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.subhead * s,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          NoticePanelRow(
            scale: s,
            compact: true,
            label: tr('Régler les notifications'),
            onSelect: () => widget.onChoice(const NoticePanelSettings()),
            child: Icon(AppIcons.settings,
                size: 20 * s, color: AppColors.textPrimary),
          ),
        ],
      ),
    );
  }
}
