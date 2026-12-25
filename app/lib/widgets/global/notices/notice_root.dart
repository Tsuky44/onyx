import 'package:material_ui/material_ui.dart';

import '../../../services/notices/notices.dart';
import 'notice_layer.dart';

/// Branche les messages sur l'app, une fois au démarrage (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
///
/// Une perte de la télé pilotée ([remoteMessages]) arrive sans geste : elle va
/// dans la cloche.
void installNotices({required Stream<String> remoteMessages}) {
  remoteMessages.listen(
      (message) => Notices.announce(message, tone: NoticeTone.warning));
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
