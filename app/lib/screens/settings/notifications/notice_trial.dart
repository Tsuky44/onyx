import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/notification_settings.dart';
import '../../../services/api_client.dart';
import '../../../services/new_episodes/new_episode_alerts.dart';
import '../../../services/notices/notices.dart';
import '../../../services/notices/server_bell_feed.dart' show noticeOf;
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/app_platform.dart';
import 'notice_group_parts.dart';
import 'notice_mock.dart';
import 'notice_settings_model.dart';

/// Essaie [kind] comme elle arrivera sur cet appareil : la carte de l'app
/// ouverte sur un ordinateur, le bandeau du haut sur un téléphone.
void testNotice(BuildContext context, NoticeKind kind) {
  if (AppPlatform.isMobile && !TvMode.detected) {
    showNoticeTest(context, kind);
  } else {
    NoticeCenter.instance.show(noticeOf(kind.sample));
  }
}

/// Fait tomber l'exemple en haut de l'écran. Le toucher montre l'appui long ;
/// toucher à côté referme.
Future<void> showNoticeTest(BuildContext context, NoticeKind kind) {
  final api = context.read<ApiClient>();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Fermer'),
    barrierColor: Colors.black.withValues(alpha: 0.74),
    transitionDuration: AppMotion.fade(context, AppMotion.reveal),
    pageBuilder: (_, __, ___) => _NoticeTest(
      kind: kind,
      onSend: NewEpisodeAlerts.supported
          ? () => sendNoticeSample(api, kind.kind)
          : null,
    ),
    transitionBuilder: (context, animation, _, child) {
      final curved =
          CurvedAnimation(parent: animation, curve: AppMotion.curve);
      if (AppMotion.reduced(context)) {
        return FadeTransition(opacity: curved, child: child);
      }
      return SlideTransition(
        position: Tween(begin: const Offset(0, -0.35), end: Offset.zero)
            .animate(curved),
        child: child,
      );
    },
  );
}

class _NoticeTest extends StatefulWidget {
  const _NoticeTest({required this.kind, required this.onSend});

  final NoticeKind kind;

  /// Nul là où le système ne montre pas de notification (le navigateur).
  final VoidCallback? onSend;

  @override
  State<_NoticeTest> createState() => _NoticeTestState();
}

class _NoticeTestState extends State<_NoticeTest> {
  bool _open = false;

  void _expand() => setState(() => _open = true);

  void _send() {
    Navigator.of(context).pop();
    widget.onSend!();
  }

  @override
  Widget build(BuildContext context) {
    final mock = AnimatedSize(
      duration: AppMotion.move(context, AppMotion.emphasis),
      curve: AppMotion.curve,
      alignment: Alignment.topCenter,
      child: NoticeMock(
        screen: AppPlatform.isAndroid
            ? NoticeScreen.android
            : NoticeScreen.iphone,
        notice: widget.kind.sample,
        expanded: _open,
        framed: false,
      ),
    );
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Material(
            type: MaterialType.transparency,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_open)
                    mock
                  else
                    Semantics(
                      button: true,
                      hint: tr('Touchez-la pour voir l’appui long'),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _expand,
                        onLongPress: _expand,
                        child: mock,
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (!_open)
                    ExcludeSemantics(
                      child: Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.surfaceHover,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            child: Text(
                              tr('Touchez-la pour voir l’appui long'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: AppType.subhead,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else ...[
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(tr('Fermer')),
                    ),
                    if (widget.onSend != null) ...[
                      const SizedBox(height: 8),
                      FilledButton(
                        style: noticeSoftButton,
                        onPressed: _send,
                        child: Text(tr('La recevoir pour de vrai')),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
