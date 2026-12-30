import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_notice.dart';
import '../../../services/notices/notice_kind_look.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../../widgets/global/notices/notice_details.dart';
import '../../../widgets/global/notices/notice_style.dart';
import 'notice_android_card.dart';
import 'sample_poster.dart';

/// Où l'on regarde l'exemple.
enum NoticeScreen { iphone, android, desktop, bell }

/// Une notification telle que l'appareil la montre : reçue, ou ouverte par un
/// appui long. Une image : rien ne s'y touche.
class NoticeMock extends StatelessWidget {
  const NoticeMock({
    super.key,
    required this.screen,
    required this.notice,
    required this.expanded,
    this.framed = true,
  });

  final NoticeScreen screen;
  final ServerNotice notice;
  final bool expanded;

  /// Faux : sans le fond d'écran, posée telle quelle sur ce qu'il y a dessous.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final mock = switch (screen) {
      NoticeScreen.iphone when expanded => _OpenCard(notice),
      NoticeScreen.android when expanded => _AndroidOpen(notice),
      NoticeScreen.iphone => _IphoneBanner(notice),
      NoticeScreen.android => _AndroidRow(notice),
      NoticeScreen.desktop => _DesktopFlight(notice),
      NoticeScreen.bell => _BellRow(notice),
    };
    return IgnorePointer(
      child: ExcludeFocus(
        child: !framed
            ? mock
            : Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
                decoration: BoxDecoration(
                  color: const Color(0xFF26343B),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: mock,
              ),
      ),
    );
  }
}

/// L'affiche de l'exemple : celle du serveur s'il en donne une, sinon une
/// affiche dessinée pour ses titres inventés. Null quand la sorte ne parle
/// d'aucun titre.
Widget? _posterOf(ServerNotice notice,
    {double? width, Alignment alignment = Alignment.center}) {
  final url = notice.posterUrl;
  if (url != null) {
    return AppNetworkImage(url: url, decodeWidth: width, alignment: alignment);
  }
  if (notice.mediaType.isEmpty) return null;
  return SamplePoster(series: notice.mediaType == 'tv');
}

class _AppMark extends StatelessWidget {
  const _AppMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(size * 0.24),
        ),
        child: Icon(AppIcons.playCircle,
            size: size * 0.6, color: AppColors.textPrimary),
      );
}

const _title = TextStyle(
  color: AppColors.textPrimary,
  fontSize: AppType.body,
  fontWeight: FontWeight.w700,
  height: 1.3,
);
const _body = TextStyle(
  color: AppColors.textPrimary,
  fontSize: AppType.subhead,
  height: 1.35,
);
const _when = TextStyle(
  color: AppColors.textSecondary,
  fontSize: AppType.footnote,
);

class _Thumb extends StatelessWidget {
  const _Thumb(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(width: 40, height: 54, child: child),
      );
}

/// Le bandeau de l'iPhone : l'app à gauche, l'affiche à droite.
class _IphoneBanner extends StatelessWidget {
  const _IphoneBanner(this.notice);

  final ServerNotice notice;

  @override
  Widget build(BuildContext context) {
    final poster = _posterOf(notice, width: 40);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF3D4246),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          const _AppMark(size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(notice.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _title),
                    ),
                    const SizedBox(width: 8),
                    Text(tr('maintenant'), style: _when),
                  ],
                ),
                Text(notice.body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: _body),
              ],
            ),
          ),
          if (poster != null) ...[const SizedBox(width: 10), _Thumb(poster)],
        ],
      ),
    );
  }
}

/// La ligne du volet d'Android.
class _AndroidRow extends StatelessWidget {
  const _AndroidRow(this.notice);

  final ServerNotice notice;

  @override
  Widget build(BuildContext context) {
    final poster = _posterOf(notice, width: 40);
    final progress = notice.progress;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2427),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _AppMark(size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Onyx, maintenant'), style: _when),
                    const SizedBox(height: 2),
                    Text(notice.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _title),
                    Text(notice.body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _body),
                  ],
                ),
              ),
              if (poster != null) ...[
                const SizedBox(width: 10),
                _Thumb(poster),
              ],
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 10),
            NoticeProgressBar(percent: progress),
          ],
        ],
      ),
    );
  }
}

/// La notification dépliée d'Android : son texte et sa barre à lui, puis notre
/// image.
class _AndroidOpen extends StatelessWidget {
  const _AndroidOpen(this.notice);

  final ServerNotice notice;

  @override
  Widget build(BuildContext context) {
    final poster = _posterOf(notice, width: 330);
    final progress = notice.progress;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2427),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _AppMark(size: 22),
              const SizedBox(width: 8),
              Text(tr('Onyx, maintenant'), style: _when),
            ],
          ),
          const SizedBox(height: 8),
          Text(notice.title, style: _title),
          if (progress != null) ...[
            const SizedBox(height: 8),
            NoticeProgressBar(percent: progress),
            const SizedBox(height: 6),
          ],
          Text(notice.body, style: _body),
          if (poster != null) ...[
            const SizedBox(height: 10),
            NoticeAndroidCard(notice: notice, poster: poster),
          ] else ...[
            if (notice.steps.isNotEmpty) ...[
              const SizedBox(height: 14),
              NoticeTimeline(steps: notice.steps),
            ],
            if (notice.facts.isNotEmpty) ...[
              const SizedBox(height: 12),
              NoticeFactRows(facts: notice.facts),
            ],
          ],
          if (notice.actions.isNotEmpty) ...[
            const SizedBox(height: 4),
            _MockActions(notice.actions, flat: true),
          ],
        ],
      ),
    );
  }
}

/// La notification ouverte de l'iPhone : l'affiche en grand, le parcours et ses heures,
/// les informations, les boutons.
class _OpenCard extends StatelessWidget {
  const _OpenCard(this.notice);

  final ServerNotice notice;

  static const _background = Color(0xFF151719);

  @override
  Widget build(BuildContext context) {
    // Le haut de l'affiche, comme sur le téléphone : au centre, les visages
    // sont coupés.
    final poster =
        _posterOf(notice, width: 330, alignment: Alignment.topCenter);
    final progress = notice.progress;
    final text = Padding(
      padding: EdgeInsets.fromLTRB(16, poster == null ? 6 : 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(notice.title,
              style: _title.copyWith(fontSize: AppType.title3)),
          const SizedBox(height: 3),
          Text(notice.body, style: _body),
          if (notice.steps.isNotEmpty) ...[
            const SizedBox(height: 16),
            NoticeTimeline(steps: notice.steps),
          ],
          if (progress != null) ...[
            const SizedBox(height: 12),
            NoticeProgressBar(percent: progress),
          ],
          if (notice.facts.isNotEmpty) ...[
            const SizedBox(height: 14),
            NoticeFactRows(facts: notice.facts),
          ],
          if (notice.actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            _MockActions(notice.actions),
          ],
        ],
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: ColoredBox(
        color: _background,
        child: poster == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [const _OpenHeader(), text],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 225,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        poster,
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: [0, 0.28, 0.6, 1],
                              colors: [
                                Color(0xB3000000),
                                Color(0x00000000),
                                Color(0x00151719),
                                _background,
                              ],
                            ),
                          ),
                        ),
                        const Align(
                          alignment: Alignment.topCenter,
                          child: _OpenHeader(),
                        ),
                      ],
                    ),
                  ),
                  text,
                ],
              ),
      ),
    );
  }
}

class _OpenHeader extends StatelessWidget {
  const _OpenHeader();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const _AppMark(size: 22),
            const SizedBox(width: 8),
            const Expanded(child: Text('Onyx', style: _title)),
            Text(tr('maintenant'), style: _title),
          ],
        ),
      );
}

class _MockActions extends StatelessWidget {
  const _MockActions(this.actions, {this.flat = false});

  final List<NoticeAction> actions;

  /// Des mots sans fond, comme les boutons d'Android.
  final bool flat;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (index, action) in actions.indexed)
            Container(
              padding: EdgeInsets.symmetric(
                  horizontal: flat ? 6 : 16, vertical: 12),
              decoration: flat
                  ? null
                  : BoxDecoration(
                      color: index == 0
                          ? AppColors.textPrimary
                          : Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(13),
                    ),
              child: Text(
                action.label,
                style: TextStyle(
                  color: flat
                      ? AppColors.accentMuted
                      : index == 0
                          ? AppColors.background
                          : AppColors.textPrimary,
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      );
}

/// La carte qui tombe sous la cloche, app ouverte sur un ordinateur.
class _DesktopFlight extends StatelessWidget {
  const _DesktopFlight(this.notice);

  final ServerNotice notice;

  @override
  Widget build(BuildContext context) {
    final poster = _posterOf(notice, width: 40);
    final look = noticeKindLook(notice.kind);
    final action = notice.actions.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(AppIcons.bell,
              size: 18, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              if (poster != null)
                _Thumb(poster)
              else
                NoticeToneBadge(tone: look.tone, size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(notice.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _title),
                    Text(notice.body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoticeStyle.detail(1)),
                  ],
                ),
              ),
              if (action != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: ShapeDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(action.label, style: NoticeStyle.action(1)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Sa ligne dans la cloche, dépliée.
class _BellRow extends StatelessWidget {
  const _BellRow(this.notice);

  final ServerNotice notice;

  @override
  Widget build(BuildContext context) {
    final poster = _posterOf(notice, width: 40);
    final progress = notice.progress;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (poster != null)
                _Thumb(poster)
              else
                NoticeArtwork(kind: notice.kind, posterUrl: null, width: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(notice.title, style: _title),
                    Text(notice.body, style: NoticeStyle.detail(1)),
                    const SizedBox(height: 2),
                    Text(tr('À l’instant'), style: _when),
                  ],
                ),
              ),
              Container(
                width: 9,
                height: 9,
                margin: const EdgeInsets.only(top: 5, left: 8),
                decoration: const BoxDecoration(
                    color: AppColors.accent, shape: BoxShape.circle),
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 10),
            NoticeProgressBar(percent: progress),
          ],
          if (notice.steps.isNotEmpty) ...[
            const SizedBox(height: 14),
            NoticeTimeline(steps: notice.steps),
          ],
          if (notice.facts.isNotEmpty) ...[
            const SizedBox(height: 12),
            NoticeFactRows(facts: notice.facts),
          ],
          if (notice.actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            _MockActions(notice.actions),
          ],
        ],
      ),
    );
  }
}
