#include "window_full_screen.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <variant>

namespace {

constexpr char kChannel[] = "onyx/window_full_screen";

// Messages non documentés par lesquels le moteur de thèmes dessine la barre
// de titre et les bords d'une fenêtre (mêmes valeurs que Chromium).
constexpr UINT kNcUahDrawCaption = 0x00AE;
constexpr UINT kNcUahDrawFrame = 0x00AF;


// DWMWA_WINDOW_CORNER_PREFERENCE et ses valeurs, absents des SDK d'avant
// Windows 11. Sous Windows 10, l'appel échoue sans conséquence : les coins y
// sont déjà droits.
constexpr DWORD kCornerPreference = 33;
constexpr DWORD kCornerDefault = 0;
constexpr DWORD kCornerSquare = 1;

void SetCorners(HWND window, DWORD preference) {
  DwmSetWindowAttribute(window, kCornerPreference, &preference,
                        sizeof(preference));
}

bool MonitorInfoFor(const RECT& rect, MONITORINFO* info) {
  info->cbSize = sizeof(MONITORINFO);
  return GetMonitorInfo(MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST),
                        info) != FALSE;
}

LONG Width(const RECT& rect) {
  return rect.right - rect.left;
}

LONG Height(const RECT& rect) {
  return rect.bottom - rect.top;
}

// La place d'avant, ramenée sur l'écran où le plein écran a fini (Win + Maj +
// flèche l'a peut-être changé d'écran) : sortir ne doit pas renvoyer la
// fenêtre sur l'autre écran.
RECT OnScreenOf(const RECT& previous, const RECT& full) {
  MONITORINFO before;
  MONITORINFO now;
  if (!MonitorInfoFor(previous, &before) || !MonitorInfoFor(full, &now) ||
      EqualRect(&before.rcMonitor, &now.rcMonitor)) {
    return previous;
  }
  const RECT& work = now.rcWork;
  const LONG width = std::min(Width(previous), Width(work));
  const LONG height = std::min(Height(previous), Height(work));
  LONG left = work.left + (previous.left - before.rcWork.left);
  LONG top = work.top + (previous.top - before.rcWork.top);
  left = std::clamp(left, work.left, work.right - width);
  top = std::clamp(top, work.top, work.bottom - height);
  return RECT{left, top, left + width, top + height};
}

// La taille d'avant, placée pour que la souris garde sa place relative dans
// l'image : on attrape le film en plein écran, il rétrécit autour du curseur
// et suit la main, comme une fenêtre agrandie qu'on détache du haut de
// l'écran.
RECT UnderCursor(const RECT& full, const RECT& previous) {
  POINT cursor;
  if (!GetCursorPos(&cursor) || Width(full) <= 0 || Height(full) <= 0) {
    return previous;
  }
  const double fx = std::clamp(
      static_cast<double>(cursor.x - full.left) / Width(full), 0.0, 1.0);
  const double fy = std::clamp(
      static_cast<double>(cursor.y - full.top) / Height(full), 0.0, 1.0);
  const LONG width = Width(previous);
  const LONG height = Height(previous);
  const LONG left = cursor.x - static_cast<LONG>(fx * width);
  const LONG top = cursor.y - static_cast<LONG>(fy * height);
  return RECT{left, top, left + width, top + height};
}

// Un rectangle d'écran en coordonnées d'espace de travail, celles de
// `WINDOWPLACEMENT` : elles diffèrent quand la barre des tâches est en haut
// ou à gauche.
RECT ToWorkspace(const RECT& rect) {
  MONITORINFO info;
  if (!MonitorInfoFor(rect, &info)) {
    return rect;
  }
  RECT result = rect;
  OffsetRect(&result, info.rcMonitor.left - info.rcWork.left,
             info.rcMonitor.top - info.rcWork.top);
  return result;
}

// L'inverse de [ToWorkspace] : la place normale que garde `WINDOWPLACEMENT`,
// en coordonnées d'écran.
RECT FromWorkspace(const RECT& rect) {
  MONITORINFO info;
  if (!MonitorInfoFor(rect, &info)) {
    return rect;
  }
  RECT result = rect;
  OffsetRect(&result, info.rcWork.left - info.rcMonitor.left,
             info.rcWork.top - info.rcMonitor.top);
  return result;
}

// Passe la fenêtre d'agrandie à normale, ou l'inverse, en un seul pas : sans
// la restaurer d'abord à sa petite taille puis l'agrandir (vu : la fenêtre
// rapetissait puis regrandissait, avec un cadre à l'ancienne entre les deux).
void Place(HWND window, const RECT& normal, UINT show) {
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  GetWindowPlacement(window, &placement);
  placement.flags = 0;
  placement.showCmd = show;
  placement.rcNormalPosition = ToWorkspace(normal);
  SetWindowPlacement(window, &placement);
}

// Fait recalculer et redessiner le cadre par DWM après un changement de
// style. Sans cela, les bords de redimensionnement d'une fenêtre sans barre
// de titre ressortent peints à l'ancienne (Windows 7) au lieu d'être
// invisibles. window_manager fait le même appel quand il change de barre.
void RefreshFrame(HWND window) {
  const MARGINS margins = {0, 0, 0, 0};
  DwmExtendFrameIntoClientArea(window, &margins);
  SetWindowPos(window, nullptr, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE |
                   SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
}

// Coupe les animations d'agrandissement et de restauration le temps d'un
// passage : le plein écran apparaît d'un coup, comme dans un lecteur vidéo.
class ScopedNoTransitions {
 public:
  explicit ScopedNoTransitions(HWND window) : window_(window) { Set(TRUE); }
  ~ScopedNoTransitions() { Set(FALSE); }

  ScopedNoTransitions(const ScopedNoTransitions&) = delete;
  ScopedNoTransitions& operator=(const ScopedNoTransitions&) = delete;

 private:
  void Set(BOOL disabled) {
    DwmSetWindowAttribute(window_, DWMWA_TRANSITIONS_FORCEDISABLED, &disabled,
                          sizeof(disabled));
  }

  HWND window_;
};

}  // namespace

WindowFullScreen::WindowFullScreen(flutter::BinaryMessenger* messenger,
                                   HWND window)
    : window_(window),
      channel_(std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, kChannel,
          &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "isFullScreen") {
          result->Success(flutter::EncodableValue(active_));
          return;
        }
        if (call.method_name() == "setFullScreen") {
          const auto* value = std::get_if<bool>(call.arguments());
          if (value == nullptr) {
            result->Error("bad-arguments", "setFullScreen expects a bool");
            return;
          }
          if (*value) {
            Enter();
          } else {
            Exit(Leave::kPrevious);
          }
          result->Success(flutter::EncodableValue(active_));
          return;
        }
        result->NotImplemented();
      });
}

WindowFullScreen::~WindowFullScreen() {
  channel_->SetMethodCallHandler(nullptr);
}

std::optional<LRESULT> WindowFullScreen::HandleMessage(HWND window,
                                                       UINT message,
                                                       WPARAM wparam,
                                                       LPARAM lparam) {
  // Le cadre à l'ancienne (barre de titre de Windows 7 par-dessus l'image) :
  // quand une fenêtre n'a pas de cadre rendu par DWM, ce qui est le cas en
  // plein écran et pendant les passages, Windows dessine lui-même sa barre
  // et ses bords dès qu'il repeint le cadre. Chromium bloque les mêmes
  // messages pour la même raison.
  if (active_ || changing_) {
    if (message == kNcUahDrawCaption || message == kNcUahDrawFrame ||
        message == WM_NCPAINT) {
      return 0;
    }
  }
  if (!active_) {
    return std::nullopt;
  }
  switch (message) {
    case WM_NCCALCSIZE:
      // Toute la fenêtre est zone cliente : pas de bord, pas de barre.
      if (wparam) {
        return 0;
      }
      break;
    case WM_SYSCOMMAND:
      switch (wparam & 0xFFF0) {
        case SC_MAXIMIZE:
          // « Agrandir » (bouton de la barre, double-clic, Win + Haut) : la
          // fenêtre sort du plein écran agrandie, au lieu d'être agrandie
          // *dans* le plein écran, l'état que window_manager ne savait plus
          // défaire.
          Exit(Leave::kMaximized);
          return 0;
        case SC_RESTORE:
          // Depuis la barre des tâches, une fenêtre réduite revient en plein
          // écran : c'est Windows qui s'en charge. Sinon (Win + Bas), on sort.
          if (IsIconic(window)) {
            break;
          }
          Exit(Leave::kPrevious);
          return 0;
        case SC_MOVE:
          // Glisser la fenêtre (l'image, la barre du haut) : elle reprend sa
          // taille sous la souris, puis Windows la déplace comme d'habitude.
          Exit(Leave::kUnderCursor);
          break;
        case SC_SIZE:
          // Pas de bord à tirer sur une fenêtre qui couvre l'écran.
          return 0;
      }
      break;
  }
  return std::nullopt;
}

void WindowFullScreen::AfterMessage(HWND window, UINT message) {
  // Un écran rebranché, un changement d'échelle, Win + Maj + flèche :
  // Windows redonne une place à la fenêtre, qui doit couvrir son écran.
  if (message != WM_WINDOWPOSCHANGED || !active_ || fitting_ ||
      IsIconic(window)) {
    return;
  }
  RECT rect;
  MONITORINFO info;
  if (!GetWindowRect(window, &rect) || !MonitorInfoFor(rect, &info) ||
      EqualRect(&rect, &info.rcMonitor)) {
    return;
  }
  FitToMonitor(0);
}

void WindowFullScreen::Enter() {
  if (active_ || IsIconic(window_)) {
    return;
  }
  ScopedNoTransitions quiet(window_);
  changing_ = true;

  RECT current;
  MONITORINFO info;
  if (!GetWindowRect(window_, &current) || !MonitorInfoFor(current, &info)) {
    changing_ = false;
    return;
  }
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  GetWindowPlacement(window_, &placement);

  maximized_before_ = IsZoomed(window_) != FALSE;
  // Agrandie, sa place d'avant est la place normale que Windows garde pour
  // elle, pas celle de l'agrandissement.
  rect_before_ =
      maximized_before_ ? FromWorkspace(placement.rcNormalPosition) : current;
  style_before_ = GetWindowLong(window_, GWL_STYLE) & ~WS_MAXIMIZE;
  ex_style_before_ = GetWindowLong(window_, GWL_EXSTYLE);

  // Le drapeau d'abord : dès le premier pas, toute la fenêtre est zone
  // cliente.
  active_ = true;
  // Le cadre retiré avant de quitter l'agrandissement, pas après. Une fenêtre
  // agrandie posée sur l'écran entier avec sa barre et ses bords encore là
  // perdait pour de bon le cadre rendu par DWM : il ne revenait ni au retour
  // des styles, ni en restaurant, ni en ré-agrandissant. Windows peignait
  // alors lui-même les bords de redimensionnement, à l'ancienne (bleu clair,
  // « Windows 7 »), invisibles tant que la fenêtre restait agrandie, visibles
  // dès qu'elle reprenait une taille normale. Mesuré
  // (`DWMWA_NCRENDERING_ENABLED`) : à 0 après agrandie → plein écran, à 1 avec
  // cet ordre.
  SetWindowLong(window_, GWL_STYLE,
                GetWindowLong(window_, GWL_STYLE) & ~(WS_CAPTION | WS_THICKFRAME));
  SetWindowLong(window_, GWL_EXSTYLE,
                ex_style_before_ & ~(WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE |
                                     WS_EX_CLIENTEDGE | WS_EX_STATICEDGE));
  if (maximized_before_) {
    // Comme Chromium, la fenêtre n'est plus « agrandie » pendant le plein
    // écran : Windows remettrait une fenêtre agrandie dans la zone de travail
    // dès que celle-ci change. Mais d'un seul pas, de l'agrandissement à
    // l'écran entier.
    Place(window_, info.rcMonitor, SW_SHOWNORMAL);
  }
  SetCorners(window_, kCornerSquare);
  FitToMonitor(SWP_FRAMECHANGED);
  changing_ = false;
  Notify();
}

void WindowFullScreen::Exit(Leave how) {
  if (!active_) {
    return;
  }
  ScopedNoTransitions quiet(window_);
  changing_ = true;
  RECT full;
  GetWindowRect(window_, &full);
  // Le drapeau tombe d'abord : les messages que déclenchent les appels
  // suivants doivent déjà voir une fenêtre ordinaire.
  active_ = false;
  SetWindowLong(window_, GWL_STYLE, style_before_);
  SetWindowLong(window_, GWL_EXSTYLE, ex_style_before_);
  SetCorners(window_, kCornerDefault);
  // Le cadre rendu à DWM avant le premier déplacement, et non après : sinon
  // les bords qui reviennent sont peints à l'ancienne le temps du passage.
  const MARGINS no_margins = {0, 0, 0, 0};
  DwmExtendFrameIntoClientArea(window_, &no_margins);

  const RECT target = how == Leave::kUnderCursor
                          ? UnderCursor(full, rect_before_)
                          : OnScreenOf(rect_before_, full);
  const bool maximize = how == Leave::kMaximized ||
                        (how == Leave::kPrevious && maximized_before_);

  if (IsIconic(window_)) {
    // Réduite (la lecture finit pendant qu'on est ailleurs) : la place d'avant
    // devient celle où elle reviendra, sans la faire réapparaître.
    WINDOWPLACEMENT placement{};
    placement.length = sizeof(placement);
    GetWindowPlacement(window_, &placement);
    placement.rcNormalPosition = ToWorkspace(target);
    placement.flags = maximize ? WPF_RESTORETOMAXIMIZED : 0;
    placement.showCmd = SW_SHOWMINNOACTIVE;
    SetWindowPlacement(window_, &placement);
  } else if (maximize) {
    // De l'écran entier à l'agrandissement d'un seul pas. Pas par
    // `SetWindowPlacement` : sur une fenêtre qui n'est pas agrandie, il la
    // pose d'abord à sa place normale puis l'agrandit, et ce passage par la
    // petite taille se voyait (vu dans la trace : 300 ms, cadre compris).
    ShowWindow(window_, SW_MAXIMIZE);
    // Agrandie, la place normale ne bouge plus la fenêtre : elle ne sert qu'à
    // « Restaurer », qui doit rendre celle d'avant le plein écran.
    Place(window_, target, SW_SHOWMAXIMIZED);
  } else {
    // Le cadre recalculé dans le même pas que le déplacement, pour qu'aucune
    // image ne montre des bords d'avant le recalcul.
    SetWindowPos(window_, nullptr, target.left, target.top, Width(target),
                 Height(target),
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER |
                     SWP_FRAMECHANGED);
  }
  // Le cadre repeint une fois la fenêtre à sa place, par DWM.
  changing_ = false;
  RefreshFrame(window_);
  Notify();
}

void WindowFullScreen::FitToMonitor(UINT extra_flags) {
  RECT rect;
  MONITORINFO info;
  if (!GetWindowRect(window_, &rect) || !MonitorInfoFor(rect, &info)) {
    return;
  }
  const RECT& screen = info.rcMonitor;
  fitting_ = true;
  SetWindowPos(window_, nullptr, screen.left, screen.top, Width(screen),
               Height(screen),
               SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER |
                   extra_flags);
  fitting_ = false;
}

void WindowFullScreen::Notify() {
  channel_->InvokeMethod(
      "fullScreenChanged", std::make_unique<flutter::EncodableValue>(active_));
}
