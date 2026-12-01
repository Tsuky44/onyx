#include "flutter_window.h"

#include <optional>

#include "angle_multithread_protection.h"
#include "flutter/generated_plugin_registrant.h"
#include "video_backdrop.h"
#include "window_full_screen.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // Avant la création du moteur, donc de l'appareil D3D11 d'ANGLE : sans cette
  // protection, la 3.50 plante au lancement une fois sur trois à une fois sur
  // dix (ADR-0167, flutter/flutter#196618). À garder tant qu'ANGLE n'exclut
  // pas de nouveau ses appels EGL des appels GL (flutter/flutter#197238).
  angle_multithread_protection::Install();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  full_screen_ = std::make_unique<WindowFullScreen>(
      flutter_controller_->engine()->messenger(), GetHandle());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  // Son canal vit sur la messagerie du moteur : il part avant lui.
  full_screen_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // La fenêtre de mpv suit celle de l'app (ADR-0061). Après le traitement du
  // message, qui redimensionne la vue Flutter, et quel que soit le plugin
  // qui l'a consommé.
  if (message == WM_WINDOWPOSCHANGED) {
    const LRESULT result = HandleMessage(hwnd, message, wparam, lparam);
    if (full_screen_) {
      full_screen_->AfterMessage(hwnd, message);
    }
    video_backdrop::Sync(hwnd);
    return result;
  }
  return HandleMessage(hwnd, message, wparam, lparam);
}

LRESULT FlutterWindow::HandleMessage(HWND hwnd, UINT const message,
                                     WPARAM const wparam,
                                     LPARAM const lparam) noexcept {
  // Le plein écran d'abord, avant window_manager qui a son propre avis sur le
  // cadre d'une fenêtre sans barre de titre.
  if (full_screen_) {
    std::optional<LRESULT> result =
        full_screen_->HandleMessage(hwnd, message, wparam, lparam);
    if (result) {
      return *result;
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
