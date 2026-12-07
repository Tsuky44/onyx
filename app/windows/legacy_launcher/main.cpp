// app.exe : l'ancien nom de l'exe d'Onyx, qui ne fait plus que lancer
// Onyx.exe a cote de lui. Voir
// docs/adr/2026-12-07-tsuky-exe-windows-renomme-onyx.md.
//
// Il sert dans trois cas : le programme de mise a jour d'une version d'avant le
// renommage le relance apres l'echange des fichiers ; les raccourcis du menu
// Demarrer et du bureau poses par un ancien installeur le visent ; un
// epinglage dans la barre des taches aussi.

#include <windows.h>

#include <string>

namespace {

constexpr wchar_t kAppExe[] = L"Onyx.exe";
// Comme le programme de mise a jour : le runner ne montre sa fenetre qu'a la
// premiere image, qui peut tarder sur un poste charge.
constexpr ULONGLONG kWindowWaitMs = 20 * 1000;

std::wstring ModuleDirectory() {
  std::wstring path(MAX_PATH, L'\0');
  for (;;) {
    const DWORD length = GetModuleFileNameW(
        nullptr, path.data(), static_cast<DWORD>(path.size()));
    if (length == 0) return std::wstring();
    if (length < path.size()) {
      path.resize(length);
      break;
    }
    path.resize(path.size() * 2);
  }
  const size_t slash = path.find_last_of(L'\\');
  return slash == std::wstring::npos ? std::wstring() : path.substr(0, slash);
}

// Ce qui suit le nom du programme dans la ligne de commande, recopie tel quel
// (guillemets compris) pour qu'Onyx.exe recoive les memes arguments. Le nom du
// programme suit sa propre regle : un guillemet ouvre ou ferme, sans
// echappement.
const wchar_t* ArgumentsAfterProgram(const wchar_t* line) {
  bool quoted = false;
  for (; *line != L'\0'; ++line) {
    if (*line == L'"') {
      quoted = !quoted;
    } else if (!quoted && (*line == L' ' || *line == L'\t')) {
      break;
    }
  }
  while (*line == L' ' || *line == L'\t') ++line;
  return line;
}

struct WindowSearch {
  DWORD pid;
  bool found;
};

BOOL CALLBACK FindVisibleWindow(HWND window, LPARAM lparam) {
  auto* search = reinterpret_cast<WindowSearch*>(lparam);
  DWORD owner = 0;
  GetWindowThreadProcessId(window, &owner);
  if (owner == search->pid && IsWindowVisible(window)) {
    search->found = true;
    return FALSE;
  }
  return TRUE;
}

// Le seul texte de ce programme : la langue suit celle de Windows, le francais
// ou l'anglais par defaut, comme l'installeur.
void ShowMissingApp() {
  const bool french =
      PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_FRENCH;
  MessageBoxW(nullptr,
              french ? L"Onyx.exe est introuvable. Réinstallez Onyx depuis la "
                       L"page de téléchargement."
                     : L"Onyx.exe is missing. Reinstall Onyx from the download "
                       L"page.",
              L"Onyx", MB_OK | MB_ICONERROR);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  const std::wstring exe = ModuleDirectory() + L"\\" + kAppExe;
  std::wstring command = L"\"" + exe + L"\"";
  const wchar_t* arguments = ArgumentsAfterProgram(GetCommandLineW());
  if (*arguments != L'\0') {
    command += L' ';
    command += arguments;
  }

  // Dossier courant herite : celui que fixait le raccourci ou le programme de
  // mise a jour pour app.exe.
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process{};
  if (!CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, FALSE, 0,
                      nullptr, nullptr, &startup, &process)) {
    ShowMissingApp();
    return 1;
  }
  CloseHandle(process.hThread);
  // Lance depuis l'explorateur, ce processus a le droit de passer au premier
  // plan : il le cede a Onyx, sinon sa fenetre s'ouvrirait derriere.
  AllowSetForegroundWindow(process.dwProcessId);

  // On ne rend la main qu'une fois la fenetre d'Onyx visible : le programme de
  // mise a jour d'avant le renommage attend la fenetre du processus qu'il a
  // lance (celui-ci) pour fermer la sienne sans trou entre les deux.
  const ULONGLONG deadline = GetTickCount64() + kWindowWaitMs;
  WindowSearch search{process.dwProcessId, false};
  while (GetTickCount64() < deadline &&
         WaitForSingleObject(process.hProcess, 100) == WAIT_TIMEOUT) {
    EnumWindows(FindVisibleWindow, reinterpret_cast<LPARAM>(&search));
    if (search.found) break;
  }
  CloseHandle(process.hProcess);
  return 0;
}
