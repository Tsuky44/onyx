import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_notice.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_deferred_keyboard.dart';
import '../../../tv/tv_mode.dart';
import 'bell_line.dart';
import 'notice_details.dart';
import 'notice_panel_row.dart';
import 'notice_style.dart';

/// Une ligne de la cloche, et son détail quand elle est dépliée : le parcours
/// et ses heures, les informations, les boutons, le motif d'un refus.
class NoticePanelLine extends StatefulWidget {
  const NoticePanelLine({
    super.key,
    required this.line,
    required this.first,
    required this.expanded,
    required this.scale,
    required this.now,
    required this.onSelect,
    required this.onOpen,
    this.onDecide,
  });

  final BellLine line;
  final bool first;
  final bool expanded;
  final double scale;
  final DateTime now;
  final VoidCallback onSelect;
  final ValueChanged<String> onOpen;
  final Future<bool> Function(ServerNotice notice, String action,
      {String? reason})? onDecide;

  @override
  State<NoticePanelLine> createState() => _NoticePanelLineState();
}

class _NoticePanelLineState extends State<NoticePanelLine> {
  final TextEditingController _reason = TextEditingController();
  bool _deciding = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _decide(String action) async {
    final decide = widget.onDecide;
    final notice = widget.line.notice;
    if (decide == null || notice == null || _deciding) return;
    // Sur un téléviseur, le motif se demande dans le dialogue de l'app, dont
    // le clavier se pilote à la télécommande.
    final typed = TvMode.isTv ? null : _reason.text.trim();
    setState(() => _deciding = true);
    await decide(notice, action,
        reason: action == NoticeAction.decline ? typed : null);
    if (mounted) setState(() => _deciding = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.scale;
    final line = widget.line;
    final notice = line.notice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NoticePanelRow(
          scale: s,
          first: widget.first,
          label: [
            if (!line.read) tr('Non lu'),
            line.title,
            line.body,
            bellAge(line.at, widget.now),
          ].join(', '),
          onSelect: widget.onSelect,
          child: _summary(s, line),
        ),
        if (notice != null && line.hasDetails)
          AnimatedSize(
            duration: AppMotion.move(context, AppMotion.emphasis),
            curve: AppMotion.curve,
            alignment: Alignment.topCenter,
            child: widget.expanded
                ? Padding(
                    padding: EdgeInsets.fromLTRB(64 * s, 2 * s, 10 * s, 14 * s),
                    child: _details(s, notice),
                  )
                : const SizedBox(width: double.infinity),
          ),
      ],
    );
  }

  Widget _summary(double s, BellLine line) {
    final notice = line.notice;
    final progress = notice?.progress;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 9 * s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notice != null)
            NoticeArtwork(
                kind: notice.kind, posterUrl: notice.posterUrl, width: 42 * s)
          else
            NoticeToneBadge(tone: line.entry!.tone, size: 42 * s),
          SizedBox(width: 12 * s),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NoticeStyle.message(s),
                ),
                if (line.body.isNotEmpty)
                  Text(
                    line.body,
                    maxLines: widget.expanded ? 8 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: NoticeStyle.detail(s),
                  ),
                if (progress != null) ...[
                  SizedBox(height: 6 * s),
                  NoticeProgressBar(percent: progress, scale: s),
                ],
                SizedBox(height: 2 * s),
                Text(
                  bellAge(line.at, widget.now),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote * s,
                  ),
                ),
              ],
            ),
          ),
          if (!line.read)
            Padding(
              padding: EdgeInsets.only(left: 10 * s, top: 6 * s),
              child: Container(
                width: 9 * s,
                height: 9 * s,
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

  Widget _details(double s, ServerNotice notice) {
    final decides =
        notice.actions.any((action) => action.id == NoticeAction.decline);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notice.steps.isNotEmpty) ...[
          SizedBox(height: 4 * s),
          NoticeTimeline(steps: notice.steps, scale: s),
          SizedBox(height: 12 * s),
        ],
        NoticeFactRows(facts: notice.facts, scale: s),
        if (decides && widget.onDecide != null && !TvMode.isTv) ...[
          SizedBox(height: 10 * s),
          _reasonField(s),
        ],
        SizedBox(height: 10 * s),
        Wrap(
          spacing: 8 * s,
          runSpacing: 8 * s,
          children: [
            for (final (index, action) in notice.actions.indexed)
              NoticePanelButton(
                label: action.label,
                scale: s,
                primary: index == 0,
                onPressed: _deciding ? null : () => _press(action),
              ),
            // Une décision ne dit pas où lire la demande en entier.
            if (notice.route.isNotEmpty &&
                !notice.actions.any((action) =>
                    action.id == NoticeAction.open ||
                    action.id == NoticeAction.watch))
              NoticePanelButton(
                label: tr('Ouvrir'),
                scale: s,
                primary: notice.actions.isEmpty,
                onPressed: () => widget.onOpen(NoticeAction.open),
              ),
          ],
        ),
      ],
    );
  }

  void _press(NoticeAction action) {
    if (action.id == NoticeAction.approve ||
        action.id == NoticeAction.decline) {
      _decide(action.id);
    } else {
      widget.onOpen(action.id);
    }
  }

  Widget _reasonField(double s) {
    final radius = BorderRadius.circular(22 * s);
    return TvDeferredKeyboard(
      borderRadius: radius,
      builder: (context, focusNode, canRequestFocus) => TextField(
        controller: _reason,
        focusNode: focusNode,
        canRequestFocus: canRequestFocus,
        enabled: !_deciding,
        // Le serveur garde 500 caractères ; le dialogue de refus, 300.
        maxLength: 300,
        style: NoticeStyle.detail(s).copyWith(color: AppColors.textPrimary),
        onSubmitted: (_) => _decide(NoticeAction.decline),
        decoration: InputDecoration(
          hintText: tr('Motif du refus'),
          counterText: '',
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.09),
          contentPadding: EdgeInsets.symmetric(horizontal: 16 * s),
          border: OutlineInputBorder(
              borderRadius: radius, borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(
              borderRadius: radius, borderSide: BorderSide.none),
          suffixIcon: Padding(
            padding: EdgeInsets.all(5 * s),
            child: IconButton.filled(
              tooltip: tr('Refuser avec ce motif'),
              onPressed:
                  _deciding ? null : () => _decide(NoticeAction.decline),
              style: IconButton.styleFrom(
                backgroundColor: AppColors.textPrimary,
                foregroundColor: AppColors.background,
              ),
              icon: Icon(AppIcons.arrowUp, size: 16 * s),
            ),
          ),
        ),
      ),
    );
  }
}
