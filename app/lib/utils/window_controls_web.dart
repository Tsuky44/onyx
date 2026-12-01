import 'dart:js_interop';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'window_frame_state.dart';

export 'window_frame_state.dart';

/// Web implementation of the window facade — see `window_controls.dart`.
///
/// A browser tab has no window to size, drag or close, so those operations are
/// no-ops. Full screen is the exception: the tab can take the whole display
/// through the Fullscreen API.
abstract final class WindowControls {
  static Future<void> initializeDesktopWindow({
    required bool hiddenTitleBar,
    required bool showWindowButtons,
  }) async {}

  /// Le plein écran porte sur la page entière et non sur la balise vidéo : le
  /// chrome et les sous-titres sont dessinés par Flutter par-dessus l'image
  /// (ADR-0031) et disparaîtraient avec le plein écran natif de `<video>`.
  ///
  /// Le navigateur refuse la demande hors d'un geste de l'utilisateur, et
  /// Safari sur iPhone n'implémente pas l'API pour un élément quelconque : dans
  /// les deux cas la page reste telle quelle, sans erreur à remonter.
  static Future<void> setFullScreen(bool value) async {
    try {
      if (value) {
        await web.document.documentElement?.requestFullscreen().toDart;
      } else if (web.document.fullscreenElement != null) {
        await web.document.exitFullscreen().toDart;
      }
    } catch (_) {
      // Refus du navigateur ou API absente : voir le commentaire ci-dessus.
    }
  }

  /// Directe, sans file d'attente : le navigateur n'accepte la demande que
  /// pendant le geste de l'utilisateur, qui ne doit pas attendre une autre.
  static Future<void> toggleFullScreen() =>
      setFullScreen(web.document.fullscreenElement == null);

  static Future<bool> isFullScreen() async =>
      web.document.fullscreenElement != null;

  static Future<bool> isMaximized() async => false;
  static Future<void> maximize() async {}
  static Future<void> unmaximize() async {}
  static Future<void> minimize() async {}
  static Future<void> close() async {}
  static Future<void> startDragging() async {}

  /// Un onglet n'a pas de fenêtre à agrandir : seul le plein écran change,
  /// y compris quand le navigateur en sort tout seul (Échap).
  static final ValueListenable<WindowFrameState> frameState = _webFrameState();

  static ValueNotifier<WindowFrameState> _webFrameState() {
    final state = ValueNotifier(
      WindowFrameState(fullScreen: web.document.fullscreenElement != null),
    );
    web.document.addEventListener(
      'fullscreenchange',
      ((web.Event _) {
        state.value = state.value.copyWith(
          fullScreen: web.document.fullscreenElement != null,
        );
      }).toJS,
    );
    return state;
  }
}

/// No-op counterpart of the native drag region.
class WindowDragArea extends StatelessWidget {
  final Widget child;

  const WindowDragArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}
