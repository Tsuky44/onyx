import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../navigation/search_route_observer.dart';
import '../../screens/player/player_screen.dart';

/// Ouvre le lecteur pour un média envoyé depuis un autre appareil du compte,
/// quel que soit l'écran affiché.
void Function(HomeMediaItem media, Duration? position) remoteControlOpener(
  GlobalKey<NavigatorState> navigatorKey,
) {
  return (media, position) {
    navigatorKey.currentState?.push(
      MaterialPageRoute(
        settings:
            const RouteSettings(name: SearchRouteObserver.playerRouteName),
        builder: (_) => PlayerScreen(
          media: media,
          resumeAtSeconds: position?.inSeconds,
        ),
      ),
    );
  };
}
