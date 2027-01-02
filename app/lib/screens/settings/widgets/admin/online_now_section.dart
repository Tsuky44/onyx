import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../../../../services/live_activity_watch.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_type.dart';
import '../live_activity_section.dart';
import '../settings_ui.dart';
import 'live_list.dart';
import 'person_avatar.dart';

/// « Connectés en ce moment » : qui a Onyx ouvert, sur quel appareil, depuis
/// quand, et ce qu'il y fait (ADR
/// 2027-01-02-fytroz-qui-est-connecte-en-ce-moment).
///
/// Une ligne par appareil : quelqu'un qui ouvre Onyx ailleurs arrive aussi.
/// Le serveur répond au moins toutes les dix secondes, ce qui suffit à tenir
/// les durées à jour sans minuterie.
class OnlineNowSection extends StatelessWidget {
  const OnlineNowSection(this.watch, {super.key});

  final LiveActivityWatch watch;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: watch,
      builder: (context, _) {
        final online = watch.online ?? const <OnlineApp>[];
        return SettingsGroup(
          title: tr('Connectés en ce moment'),
          trailing: LiveIndicator(
            link: watch.link,
            pulsing: online.isNotEmpty,
          ),
          children: [
            if (online.isEmpty)
              SettingsEmptyNote(tr('Personne n’est connecté.'),
                  icon: Icons.nights_stay_outlined)
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: LiveList<OnlineApp>(
                  items: online,
                  keyOf: (app) => app.sessionId,
                  builder: (_, app) => _OnlineRow(
                    app,
                    openFor: watch.openFor(app),
                    playing: _playing(app),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  NowPlayingSession? _playing(OnlineApp app) {
    for (final session in watch.sessions ?? const <NowPlayingSession>[]) {
      if (session.sessionId == app.sessionId) return session;
    }
    return null;
  }
}

class _OnlineRow extends StatelessWidget {
  const _OnlineRow(this.app, {required this.openFor, required this.playing});

  final OnlineApp app;
  final Duration openFor;
  final NowPlayingSession? playing;

  @override
  Widget build(BuildContext context) {
    final playing = this.playing;
    final justOpened = openFor.inMinutes < 1;
    final doing = playing != null
        ? playing.paused
            ? tr('En pause sur {0}', [playing.headline])
            : tr('Regarde {0}', [playing.headline])
        : justOpened
            ? tr('Vient d’ouvrir Onyx')
            : tr('Dans les menus');
    final lively = playing != null ? !playing.paused : justOpened;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          OnlineBadge(
            child: PersonAvatar(
              userId: app.userId,
              name: app.username,
              avatar: app.avatar,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        app.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (app.isCurrent) ...[
                      const SizedBox(width: 8),
                      SettingsPill(tr('Cet appareil')),
                    ],
                  ],
                ),
                const SizedBox(height: 1),
                DeviceLine(
                  label: app.deviceLabel,
                  client: app.client,
                  isLocal: app.isLocal,
                ),
                const SizedBox(height: 2),
                Text(
                  doing,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: lively ? AppColors.success : AppColors.textSecondary,
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            justOpened
                ? tr('à l’instant')
                : formatWatchTime(openFor.inSeconds),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.subhead,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// « TCL Smart TV · à la maison », avec l'icône de ce genre d'appareil.
class DeviceLine extends StatelessWidget {
  const DeviceLine({
    super.key,
    required this.label,
    required this.client,
    required this.isLocal,
  });

  final String label;
  final String client;
  final bool isLocal;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(deviceIconFor(client),
              size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$label · ${isLocal ? tr('à la maison') : tr('à distance')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.footnote,
              ),
            ),
          ),
        ],
      );
}
