#ifndef RUNNER_WINDOW_FULL_SCREEN_H_
#define RUNNER_WINDOW_FULL_SCREEN_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>

// Le plein écran de la fenêtre de l'app, tenu ici et non par window_manager
// (ADR 2026-12-01-tsuky-plein-ecran-windows-natif).
//
// Celui de window_manager 0.5.2 gardait un état à lui (« sans cadre »,
// « dernier état ») que plusieurs chemins laissaient faux : une fenêtre
// agrandie pendant le plein écran, et le bouton ne faisait plus rien, la
// fenêtre ne se déplaçait plus, les événements d'agrandissement se perdaient.
// Ici, un seul drapeau, et tout ce que Windows peut demander à une fenêtre en
// plein écran (agrandir, restaurer, déplacer) passe d'abord par lui.
//
// Côté Dart : `WindowControls` (`window_controls_io.dart`), sur le canal
// `onyx/window_full_screen`.
class WindowFullScreen {
 public:
  WindowFullScreen(flutter::BinaryMessenger* messenger, HWND window);
  ~WindowFullScreen();

  WindowFullScreen(const WindowFullScreen&) = delete;
  WindowFullScreen& operator=(const WindowFullScreen&) = delete;

  // À appeler avant Flutter et ses plugins : window_manager retire sinon un
  // bord de 8 px à une fenêtre sans barre de titre qui n'est pas agrandie.
  std::optional<LRESULT> HandleMessage(HWND window, UINT message,
                                       WPARAM wparam, LPARAM lparam);

  // À appeler une fois le message traité.
  void AfterMessage(HWND window, UINT message);

 private:
  // Où va la fenêtre en sortant du plein écran.
  enum class Leave {
    // Là où elle était, agrandie si elle l'était.
    kPrevious,
    // Agrandie : « Agrandir » demandé pendant le plein écran.
    kMaximized,
    // À sa taille d'avant, sous la souris : on la fait glisser.
    kUnderCursor,
  };

  void Enter();
  void Exit(Leave how);
  void FitToMonitor(UINT extra_flags);
  void Notify();

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  bool active_ = false;
  bool fitting_ = false;
  // Vrai pendant une entrée ou une sortie : le cadre n'y est pas repeint.
  bool changing_ = false;
  bool maximized_before_ = false;
  LONG style_before_ = 0;
  LONG ex_style_before_ = 0;
  RECT rect_before_{};
};

#endif  // RUNNER_WINDOW_FULL_SCREEN_H_
