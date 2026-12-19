#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "win32_window.h"

// Posted by a second instance to ask the running window to come forward.
// Defined here so both main.cpp and flutter_window.cpp agree on the value.
constexpr UINT kActivateWindowMessage = WM_APP + 1;
constexpr ULONG_PTR kOpenFileMessage = 1;
constexpr DWORD kMaxOpenFilePathBytes = 3 * 32767;

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Timer used to nudge the Flutter view into repainting after startup on
  // redirected desktops; see flutter_window.cpp.
  static constexpr UINT_PTR kRepaintNudgeTimerId = 1;
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  HWND drop_view_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      file_activation_;
  flutter::EncodableList pending_file_paths_;
  bool file_activation_ready_ = false;

  void OpenFile(std::string path);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
