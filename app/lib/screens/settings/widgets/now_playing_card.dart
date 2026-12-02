import 'package:material_ui/material_ui.dart';

import '../../../models/server_activity.dart';
import '../../../services/live_activity_watch.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import 'live_playback_progress.dart';
import 'media_thumb.dart';
import 'settings_ui.dart';

/// Une lecture en cours : qui, quoi, sur quel appareil, et où elle en est.
class NowPlayingCard extends StatelessWidget {
  const NowPlayingCard(this.session, {super.key, required this.watch});

  final NowPlayingSession session;
  final LiveActivityWatch watch;

  @override
  Widget build(BuildContext context) {
    final methodColor = playMethodColor(session.playMethod);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MediaThumb(
            posterUrl: session.posterUrl,
            width: 58,
            isShow: session.showTitle.isNotEmpty,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        session.headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: AppType.callout,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SettingsPill(
                      session.playMethod.label,
                      color: methodColor,
                    ),
                  ],
                ),
                if (session.detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    session.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.subhead),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    UserAvatar(session.username, size: 20),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        [
                          session.username,
                          if (session.deviceName.isNotEmpty) session.deviceName,
                          if (session.client.isNotEmpty) session.client,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppType.footnote),
                      ),
                    ),
                    if (session.address.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: session.address,
                        child: Icon(
                          session.isLocal
                              ? Icons.home_rounded
                              : Icons.public_rounded,
                          size: 14,
                          color: session.isLocal
                              ? AppColors.textMuted
                              : AppColors.warning,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                LivePlaybackProgress(session: session, watch: watch),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
