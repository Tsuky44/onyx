import 'package:flutter/foundation.dart';

/// Ce que les contrôles maison de la fenêtre dessinent d'elle : agrandie
/// (« Restaurer » à la place d'« Agrandir »), en plein écran (« Quitter le
/// plein écran ») et au premier plan (symboles éteints sinon, comme les
/// fenêtres de Windows).
@immutable
class WindowFrameState {
  final bool maximized;
  final bool fullScreen;
  final bool focused;

  const WindowFrameState({
    this.maximized = false,
    this.fullScreen = false,
    this.focused = true,
  });

  WindowFrameState copyWith({
    bool? maximized,
    bool? fullScreen,
    bool? focused,
  }) =>
      WindowFrameState(
        maximized: maximized ?? this.maximized,
        fullScreen: fullScreen ?? this.fullScreen,
        focused: focused ?? this.focused,
      );

  @override
  bool operator ==(Object other) =>
      other is WindowFrameState &&
      other.maximized == maximized &&
      other.fullScreen == fullScreen &&
      other.focused == focused;

  @override
  int get hashCode => Object.hash(maximized, fullScreen, focused);
}
