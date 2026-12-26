import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../models/password_reset.dart';
import '../../../navigation/notice_opener.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/notices/notices.dart';
import '../../../services/notices/server_bell_feed.dart';
import '../../../utils/launch_address.dart';
import 'notice_layer.dart';

/// Branche les messages sur l'app, une fois au démarrage (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
///
/// Une perte de la télé pilotée ([remoteMessages]) arrive sans geste : elle va
/// dans la cloche. Celle que le serveur garde suit le compte de [auth] (ADR
/// 2026-12-25-fytroz-notifications-par-groupes). Rend de quoi ouvrir une
/// notification, que la cloche et le téléphone partagent.
NoticeOpener installNotices({
  required Stream<String> remoteMessages,
  required AuthProvider auth,
  required GlobalKey<NavigatorState> navigatorKey,
}) {
  remoteMessages.listen(
      (message) => Notices.announce(message, tone: NoticeTone.warning));
  final opener = NoticeOpener(auth: auth, navigatorKey: navigatorKey);
  ServerBellFeed.instance
    ..onOpen = ((notice, {action}) {
      ServerBellFeed.instance.markRead([notice.id]);
      opener.open(NoticeTarget.of(notice, action: action));
    })
    ..follow(auth);
  // L'app web ouverte par le lien d'un mot de passe à refaire.
  final page = Uri.base;
  if (kIsWeb && PasswordResetLink.tokenIn(page) != null) {
    final link = PasswordResetLink.tryParse('$page');
    if (link != null) opener.openPasswordReset(link);
    forgetLaunchQuery();
  }
  return opener;
}

/// Les messages au-dessus de toutes les routes, dialogues compris : posé
/// dans le `builder` de `MaterialApp`, au-dessus du `Navigator`.
class NoticeRoot extends StatelessWidget {
  const NoticeRoot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        const Positioned.fill(child: NoticeLayer()),
      ],
    );
  }
}
