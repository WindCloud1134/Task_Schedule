#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "file_drop_target.h"

namespace {

// Brings the window forward when a second instance asks it to. A process that
// is not in the foreground is not always allowed to call SetForegroundWindow,
// but the OS permits it when it is handling a message like this one, so retry
// here rather than relying on the second instance's call alone.
void ActivateWindow(HWND window) {
  if (::IsIconic(window)) {
    ::ShowWindow(window, SW_RESTORE);
  }
  ::ShowWindow(window, SW_SHOW);
  ::SetForegroundWindow(window);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  const HWND view = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(view);
  auto target = Microsoft::WRL::Make<FileDropTarget>(
      view, flutter_controller_->engine()->messenger());
  if (target && SUCCEEDED(::RegisterDragDrop(view, target.Get()))) {
    drop_view_ = view;
  }
  file_activation_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "task_schedule/file_activation",
          &flutter::StandardMethodCodec::GetInstance());
  file_activation_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "ready") {
          result->NotImplemented();
          return;
        }
        file_activation_ready_ = true;
        result->Success();
        if (!pending_file_paths_.empty()) {
          file_activation_->InvokeMethod(
              "openFiles", std::make_unique<flutter::EncodableValue>(
                               std::move(pending_file_paths_)));
          pending_file_paths_.clear();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  // On desktops that are redirected (remote desktop, virtual display drivers)
  // the first frame can be presented before the window is visible, leaving a
  // blank window until the next resize. Nudge the Flutter view once after
  // startup so it repaints on its own.
  ::SetTimer(GetHandle(), kRepaintNudgeTimerId, 400, nullptr);

  return true;
}

void FlutterWindow::OnDestroy() {
  if (drop_view_) {
    ::RevokeDragDrop(drop_view_);
    drop_view_ = nullptr;
  }
  if (file_activation_) {
    file_activation_->SetMethodCallHandler(nullptr);
    file_activation_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::OpenFile(std::string path) {
  if (file_activation_ready_) {
    file_activation_->InvokeMethod(
        "openFiles", std::make_unique<flutter::EncodableValue>(
                         flutter::EncodableList{flutter::EncodableValue(path)}));
  } else {
    pending_file_paths_.emplace_back(std::move(path));
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_COPYDATA: {
      const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (data == nullptr || data->dwData != kOpenFileMessage ||
          data->lpData == nullptr || data->cbData == 0 ||
          data->cbData > kMaxOpenFilePathBytes) {
        return FALSE;
      }
      OpenFile(std::string(static_cast<const char*>(data->lpData), data->cbData));
      return TRUE;
    }
    case kActivateWindowMessage:
      ActivateWindow(hwnd);
      return 0;
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_TIMER:
      if (wparam == kRepaintNudgeTimerId) {
        ::KillTimer(hwnd, kRepaintNudgeTimerId);
        if (flutter_controller_) {
          flutter_controller_->ForceRedraw();
          // ForceRedraw only schedules a frame; resize the view by one pixel
          // and back so the surface is recreated and presented on screen.
          RECT frame = GetClientArea();
          HWND view = flutter_controller_->view()->GetNativeWindow();
          ::SetWindowPos(view, nullptr, 0, 0, frame.right - frame.left,
                         frame.bottom - frame.top, SWP_NOZORDER | SWP_NOACTIVATE);
          ::InvalidateRect(view, nullptr, TRUE);
          ::UpdateWindow(view);
        }
        return 0;
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
