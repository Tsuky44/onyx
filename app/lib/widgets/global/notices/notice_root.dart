import 'package:material_ui/material_ui.dart';

import '../../../services/notices/notice_anchor.dart';
import '../../../services/notices/notices.dart';
import 'notice_layer.dart';

/// Branche les messages sur l'app, une fois au démarrage (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
///
/// Une perte de la télé pilotée ([remoteMessages]) arrive sans geste : elle va
/// dans la cloche. Le focus est suivi pour qu'une réponse à la télécommande
/// naisse de ce qui a été pressé.
void installNotices({required Stream<String> remoteMessages}) {
  remoteMessages.listen(
      (message) => Notices.announce(message, tone: NoticeTone.warning));
  NoticeAnchor.watchFocus();
}

/// Les messages au-dessus de toutes les routes, dialogues compris : posé
/// dans le `builder` de `MaterialApp`, au-dessus du `Navigator`.
///
/// Chaque appui y est noté avant qu'un widget ne le prenne : la réponse à un
/// geste naît de là où il a eu lieu (voir [NoticeAnchor]).
class NoticeRoot extends StatelessWidget {
  const NoticeRoot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => NoticeAnchor.notePointer(event.position),
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          const Positioned.fill(child: NoticeLayer()),
        ],
      ),
    );
  }
}
