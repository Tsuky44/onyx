import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../services/notices/notice.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../../../tv/nav/tv_region.dart';
import 'notice_style.dart';

/// Ce qu'on choisit dans la cloche.
sealed class NoticePanelChoice {
  const NoticePanelChoice();
}

final class NoticePanelOpen extends NoticePanelChoice {
  const NoticePanelOpen(this.entry);
  final NoticeEntry entry;
}

final class NoticePanelClear extends NoticePanelChoice {
  const NoticePanelClear();
}

/// L'historique de la cloche, posé sous elle comme le menu du compte.
class NoticePanel extends StatelessWidget {
  const NoticePanel({
    super.key,
    required this.entries,
    required this.unseen,
    required this.scale,
    required this.onChoice,
  });

  final List<NoticeEntry> entries;

  /// Les lignes neuves à l'ouverture : elles gardent leur point.
  final Set<String> unseen;
  final double scale;
  final ValueChanged<NoticePanelChoice> onChoice;

  static const double width = 340;

  @override
  Widget build(BuildContext context) {
    final s = scale;
    return Container(
      width: width * s,
      padding: EdgeInsets.all(10 * s),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(18 * s),
        border: Border.all(color: AppColors.glassBorder),
        boxShadow: NoticeStyle.shadow(s),
      ),
      child: TvRegion.list(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(8 * s, 6 * s, 2 * s, 8 * s),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Notifications'),
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: AppType.headline * s,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (entries.isNotEmpty)
                    _PanelRow(
                      scale: s,
                      compact: true,
                      label: tr('Tout effacer'),
                      onSelect: () => onChoice(const NoticePanelClear()),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(AppIcons.clearAll,
                              size: 16 * s, color: AppColors.textSecondary),
                          SizedBox(width: 6 * s),
                          Text(
                            tr('Tout effacer'),
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: AppType.subhead * s,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (entries.isEmpty)
              _PanelRow(
                scale: s,
                first: true,
                label: tr('Rien de nouveau pour l’instant.'),
                // Une ligne qui prend le focus, pour que la télécommande ait
                // où se poser ; la toucher ferme la cloche.
                onSelect: () => Navigator.of(context).maybePop(),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 18 * s),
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
              for (final (index, entry) in entries.indexed)
                _PanelRow(
                  scale: s,
                  first: index == 0,
                  label: entry.message,
                  onSelect: () => onChoice(NoticePanelOpen(entry)),
                  child: _EntryLine(
                    entry: entry,
                    fresh: unseen.contains(entry.id),
                    scale: s,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _EntryLine extends StatelessWidget {
  const _EntryLine({
    required this.entry,
    required this.fresh,
    required this.scale,
  });

  final NoticeEntry entry;
  final bool fresh;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final s = scale;
    final detail = entry.detail;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 8 * s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NoticeToneBadge(tone: entry.tone, size: 30 * s),
          SizedBox(width: 10 * s),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NoticeStyle.message(s),
                ),
                if (detail != null)
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NoticeStyle.detail(s),
                  ),
                SizedBox(height: 2 * s),
                Text(
                  noticeAge(entry.at, DateTime.now()),
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: AppType.caption * s,
                  ),
                ),
              ],
            ),
          ),
          if (fresh)
            Padding(
              padding: EdgeInsets.only(left: 8 * s, top: 6 * s),
              child: Container(
                width: 8 * s,
                height: 8 * s,
                decoration: const BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// « À l’instant », « Il y a 5 min »… : l'âge d'une ligne de la cloche.
String noticeAge(DateTime at, DateTime now) {
  final elapsed = now.difference(at);
  if (elapsed.inMinutes < 1) return tr('À l’instant');
  if (elapsed.inHours < 1) return tr('Il y a {0} min', [elapsed.inMinutes]);
  if (elapsed.inDays < 1) return tr('Il y a {0} h', [elapsed.inHours]);
  return tr('Il y a {0} j', [elapsed.inDays]);
}

/// Une ligne qu'on touche, qu'on survole ou qu'on vise à la télécommande,
/// éclairée comme celles du menu du compte.
class _PanelRow extends StatefulWidget {
  const _PanelRow({
    required this.scale,
    required this.label,
    required this.onSelect,
    required this.child,
    this.first = false,
    this.compact = false,
  });

  final double scale;
  final String label;
  final VoidCallback onSelect;
  final Widget child;
  final bool first;
  final bool compact;

  @override
  State<_PanelRow> createState() => _PanelRowState();
}

class _PanelRowState extends State<_PanelRow> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.scale;
    final lit = _focused || _hovered;
    final radius = BorderRadius.circular(10 * s);
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: TvFocusable(
        autofocus: widget.first,
        entry: widget.first,
        focusScale: 1.0,
        showRing: false,
        borderRadius: radius,
        onSelect: widget.onSelect,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onSelect,
            child: AnimatedContainer(
              duration: AppMotion.fade(context, AppMotion.micro),
              curve: AppMotion.curve,
              padding: EdgeInsets.symmetric(
                  horizontal: (widget.compact ? 8 : 10) * s,
                  vertical: widget.compact ? 6 * s : 0),
              decoration: BoxDecoration(
                // Un voile et non le blanc plein du menu : une ligne a trois
                // textes, qui se liraient mal en noir sur blanc.
                color: lit
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.transparent,
                borderRadius: radius,
                border: Border.all(
                  color: _focused ? AppColors.focus : Colors.transparent,
                  width: 2,
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
