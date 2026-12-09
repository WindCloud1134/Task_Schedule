#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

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
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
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
