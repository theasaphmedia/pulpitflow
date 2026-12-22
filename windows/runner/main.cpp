#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

#include "app_links/app_links_plugin_c_api.h"
#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr const wchar_t kWindowTitle[] = L"PulpitFlow";
constexpr const wchar_t kScreenTitle[] = L"PulpitFlow Projector";

// Google sign-in returns to com.tai.pulpitflow://login-callback. Windows
// starts a second copy of the app with that link, so hand it to the window
// that is already open and let this copy exit.
bool SendLinkToOpenWindow() {
  HWND window = ::FindWindow(L"FLUTTER_RUNNER_WIN32_WINDOW", kWindowTitle);
  if (!window) {
    return false;
  }
  SendAppLink(window);
  if (::IsIconic(window)) {
    ::ShowWindow(window, SW_RESTORE);
  }
  ::SetForegroundWindow(window);
  return true;
}

void SetRegistryString(const std::wstring& key, const wchar_t* name,
                       const std::wstring& value) {
  ::RegSetKeyValueW(HKEY_CURRENT_USER, key.c_str(), name, REG_SZ,
                    value.c_str(),
                    static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
}

// Tells Windows, for this user only, that this program opens the app's
// sign-in links. Written on each start so it stays right if the app moves.
void RegisterLinkScheme() {
  wchar_t path[MAX_PATH];
  const DWORD length = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  if (length == 0 || length == MAX_PATH) {
    return;
  }
  const std::wstring key = L"Software\\Classes\\com.tai.pulpitflow";
  SetRegistryString(key, nullptr, L"URL:PulpitFlow");
  SetRegistryString(key, L"URL Protocol", L"");
  SetRegistryString(key + L"\\shell\\open\\command", nullptr,
                    L"\"" + std::wstring(path) + L"\" \"%1\"");
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  // The media desk starts a second copy as the projector window. It has its
  // own title so sign-in links never go to it.
  const bool is_screen =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--screen") != command_line_arguments.end();
  if (!is_screen) {
    if (SendLinkToOpenWindow()) {
      return EXIT_SUCCESS;
    }
    RegisterLinkScheme();
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(is_screen ? kScreenTitle : kWindowTitle, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
