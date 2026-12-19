#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <d3d11.h>

#include <algorithm>
#include <cstring>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Name of the named mutex used to detect another running instance.
constexpr const wchar_t kSingleInstanceMutexName[] =
    L"Local\\TaskSchedule.SingleInstance";

// Returns true when this process is the primary instance. Ownership of the
// mutex is intentionally never released: the OS drops it when the process
// exits, which is exactly the lifetime we want.
bool IsPrimaryInstance() {
  HANDLE mutex = ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutexName);
  if (mutex == nullptr) {
    // Could not create the mutex; fall back to running normally.
    return true;
  }
  if (::GetLastError() == ERROR_ALREADY_EXISTS) {
    ::CloseHandle(mutex);
    return false;
  }
  // Keep the handle open for the whole process lifetime on purpose.
  return true;
}

// Asks the primary instance to restore and focus its window, then returns.
//
// The lookup matches on window class only. Matching on the title "Task
// Schedule" used to work, but the Dart side rewrites the title to
// "Task Schedule - <file>" as soon as the first document opens, after which a
// second instance could never find the running window and would start a
// duplicate process instead of focusing the first one.
void ActivatePrimaryInstance(std::vector<std::string>& arguments) {
  HWND window = nullptr;
  for (int attempt = 0; attempt < 100 && window == nullptr; ++attempt) {
    window = ::FindWindowW(kWindowClassName, nullptr);
    if (window == nullptr) {
      ::Sleep(50);
    }
  }
  if (window == nullptr) {
    return;
  }
  if (::IsIconic(window)) {
    ::ShowWindow(window, SW_RESTORE);
  }
  ::ShowWindow(window, SW_SHOW);
  ::SetForegroundWindow(window);
  // The primary instance handles this by re-focusing (see
  // FlutterWindow::MessageHandler); a background process is not always allowed
  // to steal the foreground, so it is worth asking it to try again.
  ::PostMessageW(window, kActivateWindowMessage, 0, 0);
  for (auto& argument : arguments) {
    if (argument.empty() || argument.front() == '-' ||
        argument.size() > kMaxOpenFilePathBytes) {
      continue;
    }
    COPYDATASTRUCT message{kOpenFileMessage,
                           static_cast<DWORD>(argument.size()), argument.data()};
    ::SendMessageTimeoutW(window, WM_COPYDATA, 0,
                          reinterpret_cast<LPARAM>(&message),
                          SMTO_ABORTIFHUNG | SMTO_BLOCK, 5000, nullptr);
  }
}

// Flutter's Windows Release API cannot select the software compositor
// directly. When requested, fail only ANGLE's D3D11 device creation
// during view initialization, so Flutter takes its existing software path.
// See https://github.com/flutter/flutter/issues/190200.
HRESULT WINAPI SkipD3D11Device(
    IDXGIAdapter*, D3D_DRIVER_TYPE, HMODULE, UINT, const D3D_FEATURE_LEVEL*,
    UINT, UINT, ID3D11Device**, D3D_FEATURE_LEVEL*, ID3D11DeviceContext**) {
  return E_FAIL;
}

FARPROC WINAPI ResolveWithoutD3D11(HMODULE module, LPCSTR name) {
  if (module == ::GetModuleHandleW(L"d3d11.dll") && name != nullptr &&
      !IS_INTRESOURCE(name) && std::strcmp(name, "D3D11CreateDevice") == 0) {
    return reinterpret_cast<FARPROC>(&SkipD3D11Device);
  }
  return ::GetProcAddress(module, name);
}

class ScopedSoftwareCompositor {
 public:
  explicit ScopedSoftwareCompositor(bool enabled) {
    if (!enabled) {
      return;
    }
    auto* base = reinterpret_cast<unsigned char*>(
        ::GetModuleHandleW(L"flutter_windows.dll"));
    if (base == nullptr) {
      return;
    }
    auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(base);
    auto* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(base + dos->e_lfanew);
    const DWORD imports = nt->OptionalHeader
                              .DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT]
                              .VirtualAddress;
    if (imports == 0) {
      return;
    }
    auto* descriptor =
        reinterpret_cast<IMAGE_IMPORT_DESCRIPTOR*>(base + imports);
    for (; descriptor->Name != 0; ++descriptor) {
      if (descriptor->OriginalFirstThunk == 0) {
        continue;
      }
      auto* name = reinterpret_cast<IMAGE_THUNK_DATA*>(
          base + descriptor->OriginalFirstThunk);
      auto* target = reinterpret_cast<IMAGE_THUNK_DATA*>(
          base + descriptor->FirstThunk);
      for (; name->u1.AddressOfData != 0; ++name, ++target) {
        if (IMAGE_SNAP_BY_ORDINAL(name->u1.Ordinal)) {
          continue;
        }
        auto* entry = reinterpret_cast<IMAGE_IMPORT_BY_NAME*>(
            base + name->u1.AddressOfData);
        if (std::strcmp(entry->Name, "GetProcAddress") == 0 &&
            Replace(&target->u1.Function,
                    reinterpret_cast<ULONG_PTR>(&ResolveWithoutD3D11))) {
          return;
        }
      }
    }
  }

  ~ScopedSoftwareCompositor() {
    if (slot_ != nullptr) {
      Replace(slot_, original_);
    }
  }

  ScopedSoftwareCompositor(const ScopedSoftwareCompositor&) = delete;
  ScopedSoftwareCompositor& operator=(const ScopedSoftwareCompositor&) = delete;

 private:
  bool Replace(ULONG_PTR* slot, ULONG_PTR value) {
    DWORD protection;
    if (!::VirtualProtect(slot, sizeof(*slot), PAGE_READWRITE, &protection)) {
      return false;
    }
    original_ = *slot;
    *slot = value;
    slot_ = slot;
    DWORD ignored;
    ::VirtualProtect(slot, sizeof(*slot), protection, &ignored);
    return true;
  }

  ULONG_PTR* slot_ = nullptr;
  ULONG_PTR original_ = 0;
};

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // OLE initializes the COM apartment and enables Explorer file drops.
  if (FAILED(::OleInitialize(nullptr))) {
    return EXIT_FAILURE;
  }

  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
  // A second launch forwards its file arguments to the running window.
  if (!IsPrimaryInstance()) {
    ActivatePrimaryInstance(command_line_arguments);
    ::OleUninitialize();
    return EXIT_SUCCESS;
  }

  flutter::DartProject project(L"data");

  const bool impeller = std::find(command_line_arguments.begin(),
                                  command_line_arguments.end(),
                                  "--enable-impeller") != command_line_arguments.end();
  const bool hardware = std::find(command_line_arguments.begin(),
                                  command_line_arguments.end(),
                                  "--hardware-rendering") != command_line_arguments.end();
  // Virtual displays can report successful GPU initialization and still drop
  // every frame. Default to the working software compositor on double-click.
  const bool software_rendering = !hardware && !impeller;
  project.set_impeller_switch(impeller ? flutter::ImpellerSwitch::Enabled
                                      : flutter::ImpellerSwitch::Disabled);

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  // The default and minimum sizes live in lib/main.dart, which owns the window
  // policy through window_manager. This size only matters for the brief moment
  // before Dart takes over.
  Win32Window::Size size(1280, 800);
  {
    ScopedSoftwareCompositor compositor(software_rendering);
    if (!window.Create(L"Task Schedule", origin, size)) {
      window.Destroy();
      ::OleUninitialize();
      return EXIT_FAILURE;
    }
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    // Dispatch Alt+Enter to Flutter without generating WM_SYSCHAR, which
    // Windows treats as an unmatched menu mnemonic and beeps for.
    const bool alt_enter =
        msg.message == WM_SYSKEYDOWN && msg.wParam == VK_RETURN &&
        (HIWORD(msg.lParam) & KF_ALTDOWN) != 0 &&
        ::GetParent(msg.hwnd) == window.GetHandle();
    if (!alt_enter) {
      ::TranslateMessage(&msg);
    }
    ::DispatchMessage(&msg);
  }

  // window_manager can post WM_QUIT without destroying the HWND. Tear down
  // the view while the window can still safely handle reentrant messages and
  // before uninitializing COM.
  window.Destroy();
  ::OleUninitialize();
  return EXIT_SUCCESS;
}
