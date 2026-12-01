import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'app_platform.dart';
import 'full_screen_switch.dart';
import 'window_frame_state.dart';

export 'window_frame_state.dart';

/// Native implementation of the window facade — see `window_controls.dart`.
///
/// Every method is a no-op on the platforms that have no window (Android, iOS),
/// so callers never need to pair a call with a platform check.
abstract final class WindowControls {
  /// Sizes, centres and shows the OS window. Called once, before `runApp`.
  static Future<void> initializeDesktopWindow({
    required bool hiddenTitleBar,
    required bool showWindowButtons,
  }) async {
    if (!AppPlatform.isDesktop) return;

    await windowManager.ensureInitialized();
    final windowOptions = WindowOptions(
      size: const Size(1280, 720),
      center: true,
      backgroundColor: Colors.transparent,
      skipTaskbar: false,
      titleBarStyle:
          hiddenTitleBar ? TitleBarStyle.hidden : TitleBarStyle.normal,
      windowButtonVisibility: showWindowButtons,
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  /// Whether the OS window is currently full screen. Always false where there
  /// is no window to ask.
  static Future<bool> isFullScreen() async {
    if (!AppPlatform.isDesktop) return false;
    if (AppPlatform.isWindows) {
      return await _fullScreenChannel.invokeMethod<bool>('isFullScreen') ??
          false;
    }
    return windowManager.isFullScreen();
  }

  static Future<void> setFullScreen(bool value) => _fullScreen.set(value);

  /// Passe en plein écran ou en sort. Les demandes passent une à une
  /// ([FullScreenSwitch]) : deux bascules rapprochées ne se marchent plus
  /// dessus.
  static Future<void> toggleFullScreen() => _fullScreen.toggle();

  /// Sous Windows, le plein écran est celui du runner
  /// (`windows/runner/window_full_screen.cpp`) et non celui de window_manager,
  /// dont l'état natif se désaccordait de la fenêtre : bouton sans effet,
  /// fenêtre qu'on ne déplaçait plus (ADR
  /// 2026-12-01-tsuky-plein-ecran-windows-natif).
  static const MethodChannel _fullScreenChannel =
      MethodChannel('onyx/window_full_screen');

  static final FullScreenSwitch _fullScreen = FullScreenSwitch(
    read: isFullScreen,
    write: _writeFullScreen,
  );

  static Future<void> _writeFullScreen(bool value) async {
    if (!AppPlatform.isDesktop) return;
    if (AppPlatform.isWindows) {
      final now = await _fullScreenChannel.invokeMethod<bool>(
        'setFullScreen',
        value,
      );
      _WindowFrameWatch.instance.fullScreenChanged(now ?? value);
      return;
    }
    await windowManager.setFullScreen(value);
  }

  static Future<bool> isMaximized() async {
    if (!AppPlatform.isDesktop) return false;
    return windowManager.isMaximized();
  }

  static Future<void> maximize() async {
    if (!AppPlatform.isDesktop) return;
    await windowManager.maximize();
  }

  static Future<void> unmaximize() async {
    if (!AppPlatform.isDesktop) return;
    await windowManager.unmaximize();
  }

  static Future<void> minimize() async {
    if (!AppPlatform.isDesktop) return;
    await windowManager.minimize();
  }

  static Future<void> close() async {
    if (!AppPlatform.isDesktop) return;
    await windowManager.close();
  }

  /// Déplace la fenêtre avec la souris. En plein écran, elle en sort d'abord :
  /// c'est le geste de qui veut emmener le film ailleurs. Sous Windows, le
  /// runner s'en charge à la réception du déplacement, et la fenêtre reprend
  /// sa taille sous la souris.
  static Future<void> startDragging() async {
    if (!AppPlatform.isDesktop) return;
    if (!AppPlatform.isWindows && await isFullScreen()) {
      await setFullScreen(false);
    }
    await windowManager.startDragging();
  }

  /// L'état de la fenêtre, suivi par ses événements et non relu après nos
  /// seuls clics : un double-clic sur l'en-tête, Win + Haut ou un glissement
  /// contre le bord de l'écran l'agrandissent aussi.
  static ValueListenable<WindowFrameState> get frameState =>
      _WindowFrameWatch.instance;
}

class _WindowFrameWatch extends ValueNotifier<WindowFrameState>
    with WindowListener {
  _WindowFrameWatch() : super(const WindowFrameState()) {
    if (!AppPlatform.isDesktop) return;
    windowManager.addListener(this);
    if (AppPlatform.isWindows) {
      // Le runner prévient quand le plein écran change sans nous : glisser la
      // fenêtre ou « Agrandir » l'en font sortir.
      WindowControls._fullScreenChannel.setMethodCallHandler((call) async {
        if (call.method == 'fullScreenChanged' && call.arguments is bool) {
          fullScreenChanged(call.arguments as bool);
        }
      });
    }
    unawaited(_seed());
  }

  static final instance = _WindowFrameWatch();

  Future<void> _seed() async {
    try {
      value = WindowFrameState(
        maximized: await windowManager.isMaximized(),
        fullScreen: await WindowControls.isFullScreen(),
        focused: await windowManager.isFocused(),
      );
    } on Exception catch (error) {
      // Pas de greffon de fenêtre (tests sur un poste Windows) : l'état par
      // défaut, agrandie non et au premier plan, est celui d'un démarrage.
      debugPrint('WindowFrameState: état initial illisible ($error)');
    }
  }

  void fullScreenChanged(bool fullScreen) =>
      value = value.copyWith(fullScreen: fullScreen);

  // Sous macOS, window_manager prévient lui-même. Sous Windows, son plein
  // écran n'est plus utilisé et ces deux-là ne viennent plus.
  @override
  void onWindowEnterFullScreen() => fullScreenChanged(true);

  @override
  void onWindowLeaveFullScreen() => fullScreenChanged(false);

  @override
  void onWindowMaximize() => value = value.copyWith(maximized: true);

  @override
  void onWindowUnmaximize() => value = value.copyWith(maximized: false);

  @override
  void onWindowFocus() => value = value.copyWith(focused: true);

  @override
  void onWindowBlur() => value = value.copyWith(focused: false);
}

/// Region that moves the OS window when dragged. Transparent passthrough where
/// there is no window.
class WindowDragArea extends StatelessWidget {
  final Widget child;

  const WindowDragArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!AppPlatform.isDesktop) return child;
    return DragToMoveArea(child: child);
  }
}
